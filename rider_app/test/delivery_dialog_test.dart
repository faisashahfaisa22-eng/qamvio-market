import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_rider/delivery_dialog.dart';

void main() {
  testWidgets('validate OTP and COD, close with focus, reopen and cancel', (tester) async {
    final results = <DeliveryEntry?>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          results.add(await showDialog<DeliveryEntry>(
            context: context,
            builder: (_) => const DeliveryDialog(order: 'Test', expected: 640),
          ));
        },
        child: const Text('Open'),
      ),
    ))));
    Future<void> open() async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }
    await open();
    final fields = find.byType(TextFormField);
    final confirm = find.byType(FilledButton);
    await tester.enterText(fields.first, '123');
    await tester.enterText(fields.last, '640');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.enterText(fields.first, '012345');
    await tester.enterText(fields.last, '639');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await tester.enterText(fields.last, '۶۴۰');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(results.single, ('012345', 640));
    await open();
    await tester.enterText(fields.first, '000001');
    await tester.tap(find.text('بېرته'));
    await tester.pumpAndSettle();
    expect(results.length, 2);
    expect(results.last, isNull);
    expect(tester.takeException(), isNull);
  });
}
