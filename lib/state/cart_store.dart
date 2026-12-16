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

  bool add(Map<String, dynamic> product) {
    if (_items.isNotEmpty &&
        _items.values.first['shop_id'] != product['shop_id']) {
      return false;
    }

    final id = product['id'].toString();
    if (_items.containsKey(id)) {
      _items[id]!['qty'] = (_items[id]!['qty'] as int) + 1;
    } else {
      _items[id] = {...product, 'qty': 1};
    }

    notifyListeners();
    return true;
  }

  void changeQty(String id, int delta) {
    if (!_items.containsKey(id)) return;

    final next = (_items[id]!['qty'] as int) + delta;
    if (next <= 0) {
      _items.remove(id);
    } else {
      _items[id]!['qty'] = next;
    }

    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
}
