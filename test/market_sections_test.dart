import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/widgets/market_sections.dart';

void main() {
  testWidgets('two RTL columns link to categories and show only real savings', (tester) async {
    String? selected;
    final items = [for (var i = 0; i < 4; i++)
      <String, dynamic>{'category_id': '$i', 'name': 'Item $i', 'stock_qty': 1, 'price': 50}];
    await tester.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.rtl,
      child: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 320,
        child: MarketSections(products: items,
          categories: [for (var i = 0; i < 4; i++) {'id': '$i', 'name_ps': 'Group $i'}],
          offers: [{...items.first, 'regular_price': 80},
            {...items.last, 'regular_price': 50}, {...items[1], 'regular_price': 90, 'stock_qty': 0}],
          openProduct: (p) => selected = p['name'], openCategory: (id) => selected = id,
          showAll: () => selected = 'all', showOffers: () => selected = 'offers')))))));
    final start = tester.getCenter(find.text('Group 0'));
    expect(start.dx, greaterThan(tester.getCenter(find.text('Group 1')).dx));
    expect(start.dy, lessThan(tester.getCenter(find.text('Group 2')).dy));
    await tester.tap(find.text('Group 0'));
    expect(selected, '0');
    await tester.tap(find.text('د کټګوریو نوي توکي'));
    expect(selected, 'all');
    expect(find.text('80 AFN'), findsOneWidget);
    expect(find.text('50 AFN'), findsOneWidget);
    expect(find.text('90 AFN'), findsNothing);
    await tester.ensureVisible(find.text('Item 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Item 0'));
    expect(selected, 'Item 0');
    await tester.tap(find.text('په تخفیف کې توکي'));
    expect(selected, 'offers');
  });
}
