import 'package:flutter/foundation.dart';

/// Holds the buyer's current cart.
///
/// A cart is restricted to products from one shop so checkout always has
/// a single seller/order context.
class CartStore extends ChangeNotifier {
  final Map<String, Map<String, dynamic>> _items = {};

  List<Map<String, dynamic>> get items => _items.values.toList();

  int get count =>
      _items.values.fold(0, (total, product) => total + (product['qty'] as int));

  int get total => _items.values.fold(
        0,
        (sum, product) =>
            sum + ((product['price'] as num).toInt() * (product['qty'] as int)),
      );

  int quantity(String id) => _items[id]?['qty'] as int? ?? 0;

  bool add(Map<String, dynamic> product) => tryAdd(product) == null;

  String? tryAdd(Map<String, dynamic> product) {
    if (_items.isNotEmpty &&
        _items.values.first['shop_id'] != product['shop_id']) {
      return 'په یوه فرمایش کې د یوه دوکان توکي اخیستل کېږي.';
    }

    final id = product['id'].toString();
    final next = quantity(id) + 1;
    final existing = _items[id];
    final stock = (product['stock_qty'] ?? existing?['stock_qty']) as num?;
    if (stock != null && next > stock.floor()) {
      return 'موجودي: ${stock.floor()}، په ټوکرۍ کې: ${next - 1}';
    }
    if (existing != null && existing['price'] != product['price']) {
      return 'بیه بدله شوې ده. پخوانی توکی لرې کړه او بیا یې زیات کړه.';
    }
    _items[id] = {...?existing, ...product, 'qty': next};
    notifyListeners();
    return null;
  }

  void changeQty(String id, int delta) {
    final item = _items[id];
    if (item == null) return;
    final next = quantity(id) + delta;
    final stock = item['stock_qty'] as num?;
    if (delta > 0 && stock != null && next > stock.floor()) return;
    if (next <= 0) {
      _items.remove(id);
    } else {
      item['qty'] = next;
    }
    notifyListeners();
  }

  void restoreOrder(List<Map<String,dynamic>> rows) {
    if(_items.isNotEmpty || rows.isEmpty || rows.any((row)=>row['shop_id']!=rows.first['shop_id'] ||
       row['qty'] is! int || row['qty']<=0 || row['qty']>row['stock_qty'])) {
      throw const FormatException('Invalid reorder');
    }
    for(final row in rows){
      _items[row['id'].toString()]={...row};
    }
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
}
