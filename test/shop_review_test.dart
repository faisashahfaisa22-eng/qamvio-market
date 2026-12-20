import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/widgets/shop_panel.dart';

void main() {
  testWidgets('Review needs stars and sends trimmed comment', (tester) async {
    int? rating;
    String? comment;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showDialog<bool>(context: context, builder: (_) =>
        ReviewDialog(submit: (r, c) async { rating = r; comment = c; })),
        child: const Text('Review'))))));
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.byTooltip('4 / 5'));
    await tester.enterText(find.byType(TextField), '  Good  ');
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(rating, 4);
    expect(comment, 'Good');
    expect(find.byType(ReviewDialog), findsNothing);
  });
}
