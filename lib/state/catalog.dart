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
    this.search = '', this.category, this.available = false,
    this.order = PriceOrder.recent, this.saved,
  });

  final String search;
  final String? category;
  final bool available;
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
