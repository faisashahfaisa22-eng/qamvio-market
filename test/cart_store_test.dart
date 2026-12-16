import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/state/cart_store.dart';

void main() {
  group('CartStore', () {
    Map<String, dynamic> product({
      required String id,
      required String shopId,
      required num price,
    }) {
      return {
        'id': id,
        'shop_id': shopId,
        'price': price,
        'name': 'Test product $id',
      };
    }

    test('adds a product and calculates count and total', () {
      final cart = CartStore();

      expect(cart.add(product(id: 'p1', shopId: 'shop-a', price: 125)), isTrue);
      expect(cart.items, hasLength(1));
      expect(cart.count, 1);
      expect(cart.total, 125);
      expect(cart.items.single['qty'], 1);
    });

    test('adding the same product increases its quantity', () {
      final cart = CartStore();
      final item = product(id: 'p1', shopId: 'shop-a', price: 125);

      expect(cart.add(item), isTrue);
      expect(cart.add(item), isTrue);

      expect(cart.items, hasLength(1));
      expect(cart.items.single['qty'], 2);
      expect(cart.count, 2);
      expect(cart.total, 250);
    });

    test('supports multiple products from the same shop', () {
      final cart = CartStore();

      expect(cart.add(product(id: 'p1', shopId: 'shop-a', price: 100)), isTrue);
      expect(cart.add(product(id: 'p2', shopId: 'shop-a', price: 250)), isTrue);

      expect(cart.items, hasLength(2));
      expect(cart.count, 2);
      expect(cart.total, 350);

      cart.changeQty('p1', 2);
      expect(cart.count, 4);
      expect(cart.total, 550);
      cart.dispose();
    });

    test('does not mix products from different shops', () {
      final cart = CartStore();

      expect(
        cart.add(product(id: 'p1', shopId: 'shop-a', price: 100)),
        isTrue,
      );
      expect(
        cart.add(product(id: 'p2', shopId: 'shop-b', price: 200)),
        isFalse,
      );

      expect(cart.items, hasLength(1));
      expect(cart.items.single['id'], 'p1');
      expect(cart.count, 1);
      expect(cart.total, 100);
    });

    test('does not notify listeners when a different shop is rejected', () {
      final cart = CartStore();
      cart.add(product(id: 'p1', shopId: 'shop-a', price: 100));
      var notifications = 0;
      cart.addListener(() => notifications++);

      final added = cart.add(
        product(id: 'p2', shopId: 'shop-b', price: 200),
      );

      expect(added, isFalse);
      expect(notifications, 0);
      expect(cart.count, 1);
      expect(cart.total, 100);
      cart.dispose();
    });

    test('decreases quantity and removes item at zero', () {
      final cart = CartStore();
      cart.add(product(id: 'p1', shopId: 'shop-a', price: 75));
      cart.add(product(id: 'p1', shopId: 'shop-a', price: 75));

      cart.changeQty('p1', -1);
      expect(cart.items.single['qty'], 1);
      expect(cart.count, 1);
      expect(cart.total, 75);

      cart.changeQty('p1', -1);
      expect(cart.items, isEmpty);
      expect(cart.count, 0);
      expect(cart.total, 0);
    });

    test('ignores quantity changes for unknown products', () {
      final cart = CartStore();

      expect(() => cart.changeQty('missing', -1), returnsNormally);
      expect(cart.items, isEmpty);
    });

    test('clear removes every item', () {
      final cart = CartStore()
        ..add(product(id: 'p1', shopId: 'shop-a', price: 100))
        ..add(product(id: 'p2', shopId: 'shop-a', price: 50));

      cart.clear();

      expect(cart.items, isEmpty);
      expect(cart.count, 0);
      expect(cart.total, 0);
    });

    test('notifies listeners when cart state changes', () {
      final cart = CartStore();
      var notifications = 0;
      cart.addListener(() => notifications++);

      cart.add(product(id: 'p1', shopId: 'shop-a', price: 100));
      cart.changeQty('p1', 1);
      cart.clear();

      expect(notifications, 3);
      cart.dispose();
    });
  });
}
