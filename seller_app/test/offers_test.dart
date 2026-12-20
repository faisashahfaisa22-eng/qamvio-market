import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/main.dart' show OfferDialog;

void main() {
  testWidgets('Offer must lower the price and stay positive', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OfferDialog(price: 100)));
    for (final price in ['0','100','110','-5','90']) {
      await tester.enterText(find.byType(TextField), price);
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed != null, price == '90');
    }
  });
  testWidgets('End discount restores original price only', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OfferDialog(price: 80, original: 100)));
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('100 AFN'), findsOneWidget);
  });
}
