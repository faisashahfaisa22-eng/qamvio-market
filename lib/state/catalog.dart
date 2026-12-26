import 'package:shared_preferences/shared_preferences.dart';

typedef Product = Map<String, dynamic>;

enum PriceOrder {
  recent('تازه شوي'), low('ارزانه لومړی'), high('ګران لومړی');
  const PriceOrder(this.label);
  final String label;
}

class SavedProducts {
  SavedProducts(String user) : key = 'market.saved.v1.$user';
  final String key;

  Future<Set<String>> read() async =>
      (await SharedPreferences.getInstance()).getStringList(key)?.toSet() ?? <String>{};

  Future<void> write(Set<String> ids) async {
    final stored = await (await SharedPreferences.getInstance()).setStringList(key, ids.toList());
    if (!stored) throw StateError('Could not save selection');
  }
}

class CatalogQuery {
  const CatalogQuery({
    this.search = '', this.category, this.available = false, this.deals = false,
    this.order = PriceOrder.recent, this.saved,
  });

  final String search;
  final String? category;
  final bool available;
  final bool deals;
  final PriceOrder order;
  final Set<String>? saved;
  static const pageSize = 24;

  String get pattern => '%${search.trim().replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';

  // Keep each saved-list request short enough for mobile HTTP clients.
  Future<List<Product>> page(int offset,
      Future<List<Product>> Function(List<String>? ids, int start, int end) fetch) async {
    if (saved == null) return fetch(null, offset, offset + pageSize);
    final ids = saved!.toList();
    final rows = <Product>[];
    for (var i = 0; i < ids.length; i += pageSize) {
      rows.addAll(await fetch(ids.skip(i).take(pageSize).toList(), 0, pageSize));
    }
    rows.sort((a, b) {
      if (order != PriceOrder.recent) {
        final price = (a['price'] as num).compareTo(b['price'] as num);
        if (price != 0) return order == PriceOrder.low ? price : -price;
      }
      final date = b['updated_at'].toString().compareTo(a['updated_at'].toString());
      return date != 0 ? date : a['id'].toString().compareTo(b['id'].toString());
    });
    return rows;
  }
}

class SearchHistory {
  SearchHistory(String user) : key = 'market.history.v1.$user';
  final String key;

  Future<List<String>> read() async =>
      (await SharedPreferences.getInstance()).getStringList(key) ?? [];

  Future<void> remember(String input) async {
    final term = input.trim();
    if (term.isEmpty || term.length > 120) return;
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getStringList(key) ?? [];
    final next = [term, ...previous.where((v) => v.toLowerCase() != term.toLowerCase())];
    if (!await prefs.setStringList(key, next.take(10).toList())) {
      throw StateError('History unavailable');
    }
  }

  Future<void> clear() async {
    if (!await (await SharedPreferences.getInstance()).remove(key)) {
      throw StateError('History unavailable');
    }
  }
}

String? sharedProductId(String term) => RegExp(
  r'\bQM-P-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b',
  caseSensitive: false,
).firstMatch(term)?.group(1)?.toLowerCase();

String productMessage(Product p) => [
  'QAMVIO MARKET',
  p['name'].toString(),
  "${p['price']} AFN",
  'د محصول موندلو لپاره دا کوډ په QAMVIO MARKET کې ولټوه',
  "QM-P-${p['id']}",
].join('\n');

Set<String> titleWords(Product p) => p['name'].toString().toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((word) => word.length >= 3).toSet();

List<Product> relatedProducts(Product current, List<Product> candidates) {
  final words = titleWords(current);
  final scores = <String, int>{};
  final results = <Product>[];
  for (final p in candidates) {
    final id = p['id'].toString();
    if (id == current['id'] || scores.containsKey(id) || p['deleted_at'] != null ||
        p['is_listed'] != true || (p['stock_qty'] as num? ?? 0) < 1) continue;
    final shared = words.intersection(titleWords(p)).length;
    final category = current['category_id'] != null && current['category_id'] == p['category_id'];
    if (!category && shared == 0) continue;
    scores[id] = shared * 3 + (category ? 2 : 0) + (current['shop_id'] == p['shop_id'] ? 1 : 0);
    results.add(p);
  }
  results.sort((a,b) => scores[b['id']]!.compareTo(scores[a['id']]!));
  return results.take(6).toList();
}

Future<void> clearCatalogPages(String account) async {
  final prefs = await SharedPreferences.getInstance();
  final prefix = 'market.catalog.page.v1.$account.';
  for (final key in prefs.getKeys().where((key) => key.startsWith(prefix)).toList()) {
    if (!await prefs.remove(key)) throw StateError('Cache unavailable');
  }
}
