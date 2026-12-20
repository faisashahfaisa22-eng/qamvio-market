import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/main.dart';
import 'package:qamvio_market/state/catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('favorites are stored separately for each buyer', () async {
    await SavedProducts('a').write({'one'});
    expect(await SavedProducts('b').read(), isEmpty);
    expect(await SavedProducts('a').read(), {'one'});
  });

  test('catalog pages use a lookahead and escape wildcard input', () async {
    const q = CatalogQuery(search: '50%_');
    expect(q.pattern, r'%50\%\_%');
    await q.page(24, (ids, start, end) async {
      expect(ids, isNull);
      expect([start, end], [24, 48]);
      return [];
    });
  });

  test('saved items sort across request boundaries', () async {
    final ids = List.generate(50, (i) => '$i').toSet();
    for (final order in [PriceOrder.high, PriceOrder.low]) {
      final rows = await CatalogQuery(saved: ids, order: order).page(0, (batch, a, b) async {
        expect(batch!.length, lessThanOrEqualTo(24));
        return [for (final id in batch) {'id': id, 'price': int.parse(id)}];
      });
      expect(rows.length, 50);
      expect(rows.first['price'], order == PriceOrder.high ? 49 : 0);
    }
  });

  testWidgets('filter, select category, save and remove a product', (tester) async {
    late CatalogQuery latest;
    await tester.pumpWidget(MaterialApp(home: HomeScreen(
      account: 'alice',
      fetchCategories: () async => [{'id': 'c', 'name_ps': 'ساعتونه'}],
      fetchProducts: (query, offset) async {
        latest = query;
        if (query.saved?.isEmpty == true) return [];
        return [{'id': '1', 'name': 'Watch', 'price': 3000, 'stock_qty': 2}];
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ساعتونه'));
    await tester.pumpAndSettle();
    expect(latest.category, 'c');
    await tester.tap(find.text('یوازې موجود'));
    await tester.pumpAndSettle();
    expect(latest.available, isTrue);
    await tester.enterText(find.byType(TextField), 'watch');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(latest.search, 'watch');
    await tester.tap(find.byTooltip('خوښو ته زیات کړه'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('زما خوښې (1)'));
    await tester.pumpAndSettle();
    expect(latest.saved, {'1'});
    expect(latest.search, isEmpty);
    await tester.tap(find.byTooltip('له خوښو لرې کړه'));
    await tester.pumpAndSettle();
    expect(find.text('Watch'), findsNothing);
    expect(await SavedProducts('alice').read(), isEmpty);
  });
}
