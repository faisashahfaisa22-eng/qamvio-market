import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/main.dart' show HomeScreen;
import 'package:qamvio_market/state/catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('lite mode skips offers and voice selection runs a search', (tester) async {
    SharedPreferences.setMockInitialValues({'market.lite.v1.one': true});
    final calls = <CatalogQuery>[];
    const channel = MethodChannel('qamvio/checkout');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'voiceSearch');
      expect(call.arguments, 'ps-AF');
      return '  مڼه  ';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(home: HomeScreen(account: 'one',
      fetchCategories: () async => [],
      fetchProducts: (filter, offset) async { calls.add(filter); return []; },
    )));
    await tester.pumpAndSettle();
    expect(calls.single.deals, isFalse);
    await tester.tap(find.byTooltip('غږیز لټون'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('پښتو').last);
    await tester.pumpAndSettle();
    expect(calls.last.search, 'مڼه');
    expect(calls.length, 2);
  });

  test('erase private catalog queries only for the selected account', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('market.catalog.page.v1.one.query', '[]');
    await prefs.setString('market.catalog.page.v1.one2.query', '[]');
    await prefs.setBool('market.lite.v1.one', true);
    await clearCatalogPages('one');
    expect(prefs.containsKey('market.catalog.page.v1.one.query'), isFalse);
    expect(prefs.containsKey('market.catalog.page.v1.one2.query'), isTrue);
    expect(prefs.getBool('market.lite.v1.one'), isTrue);
  });

  test('search history is scoped, bounded, deduplicated and erasable', () async {
    final history = SearchHistory('first');
    for (int i = 0; i < 12; i++) {
      await history.remember('Item $i');
    }
    await history.remember(' item 8 ');
    final rows = await history.read();
    expect(rows.length, 10);
    expect(rows.first, 'item 8');
    expect(rows, isNot(contains('Item 8')));
    expect(await SearchHistory('second').read(), isEmpty);
    await history.clear();
    expect(await history.read(), isEmpty);
  });

  test('share message maps to product and omits internal data', () {
    const id = '0f41465e-175e-45d2-bc81-0f86cda7ef4a';
    final message = productMessage({'id':id, 'name':'Watch', 'price':450, 'shop_id':'private'});
    expect(sharedProductId(message), id);
    expect(sharedProductId('QM-P-invalid'), isNull);
    expect(message, contains('450 AFN'));
    expect(message, isNot(contains('private')));
  });

  test('only available related items appear once, best match first', () {
    const p = {'id':'p', 'name':'Apple Watch', 'category_id':'c','is_listed':true, 'stock_qty':2};
    final rows = relatedProducts(p, [
      p, {...p,'id':'x','stock_qty':0}, {...p,'id':'d','deleted_at':'date'},
      {...p,'id':'y','is_listed':false}, {...p,'id':'b','name':'Clock'},
      {...p,'id':'a','name':'Apple Watch Band'}, {...p,'id':'a'},
      {...p,'id':'z','category_id':'other','name':'Rice'},
    ]);
    expect(rows.map((r) => r['id']), ['a','b']);
  });

  testWidgets('open deals then repeat a saved search', (tester) async {
    late CatalogQuery latest;
    await SearchHistory('one').remember('Watch');
    await tester.pumpWidget(MaterialApp(home: HomeScreen(account: 'one',
      fetchCategories: () async => [],
      fetchProducts: (filter, offset) async { latest = filter; return []; },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ځانګړي تخفیفونه'));
    await tester.pumpAndSettle();
    expect(latest.deals, isTrue);
    await tester.tap(find.byTooltip('وروستي لټونونه'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();
    expect(latest.deals, isFalse);
    expect(latest.search, 'Watch');
  });
}
