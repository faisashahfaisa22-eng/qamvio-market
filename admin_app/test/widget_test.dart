import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_admin/main.dart';

void main() {
  testWidgets('login requests both credentials', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AdminLogin()));
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.tap(find.text('ننوتل'));
    await tester.pump();
    expect(find.text('ایمیل او پټنوم ولیکه.'), findsOneWidget);
  });
  for (final access in [true, false, null]) {
    testWidgets('admin permission $access', (tester) async {
      await tester.pumpWidget(MaterialApp(home: AdminGate(
        check: () async => access ?? (throw Exception('unavailable')),
        dashboard: (_) => const Text('dashboard'),
      )));
      expect(find.text('dashboard'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('dashboard'), access == true ? findsOneWidget : findsNothing);
      expect(find.byType(ErrorScreen), access == true ? findsNothing : findsOneWidget);
    });
  }
}
