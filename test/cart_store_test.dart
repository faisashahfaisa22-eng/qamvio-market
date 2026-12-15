import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/main.dart' show CartStore;

void main() {
  group('Buyer cart rules', () {
    late CartStore cart;

    setUp(() {
      cart = CartStore();
    });

    test('adds products and calculates quantities and totals', () {
      expect(
        cart.add({'id': 'p1', 'shop_id': 's1', 'price': 120}),
        isTrue,
      );
      expect(
        cart.add({'id': 'p2', 'shop_id': 's1', 'price': 80}),
        isTrue,
      );
      expect(cart.count, 2);
      expect(cart.total, 200);

      cart.add({'id': 'p1', 'shop_id': 's1', 'price': 120});
      expect(cart.count, 3);
      expect(cart.total, 320);
    });

    test('prevents mixing products from different shops in one order', () {
      cart.add({'id': 'p1', 'shop_id': 's1', 'price': 120});

      expect(
        cart.add({'id': 'p2', 'shop_id': 's2', 'price': 80}),
        isFalse,
      );
      expect(cart.count, 1);
      expect(cart.total, 120);
    });

    test('removes an item when its quantity reaches zero', () {
      cart.add({'id': 'p1', 'shop_id': 's1', 'price': 120});
      cart.changeQty('p1', -1);

      expect(cart.items, isEmpty);
      expect(cart.count, 0);
      expect(cart.total, 0);
    });

    test('clear empties the cart', () {
      cart.add({'id': 'p1', 'shop_id': 's1', 'price': 120});
      cart.clear();

      expect(cart.items, isEmpty);
      expect(cart.count, 0);
      expect(cart.total, 0);
    });
  });
}
