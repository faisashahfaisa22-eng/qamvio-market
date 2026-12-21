import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:qamvio_market/main.dart';
import 'package:qamvio_market/widgets/photo_viewer.dart';
import 'package:qamvio_market/state/cart_store.dart';

void main() {
  const product = {'id':'p', 'shop_id':'s', 'price': 140, 'stock_qty': 2, 'name':'Watch'};
  test('stock applies to card, details and cart', () {
    final cart = CartStore();
    expect(cart.add({...product, 'stock_qty': 0}), isFalse);
    expect(cart.add(product), isTrue);
    cart.changeQty('p', 2);
    expect(cart.count, 1);
    expect(cart.add(product), isTrue);
    expect(cart.add(product), isFalse);
    cart.changeQty('p', 1);
    expect(cart.total, 280);
    cart.changeQty('p', -1);
    expect(cart.add({...product, 'price': 200}), isFalse);
    expect(cart.total, 140);
    cart.dispose();
  });

  testWidgets('cart opens from details and disables increase at the stock limit', (tester) async {
    final cart = CartStore()..add(product);
    addTearDown(cart.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: cart,
      child: const MaterialApp(home: ProductDetailsScreen(product: product))));
    await tester.tap(find.byTooltip('ټوکرۍ وګوره'));
    await tester.pumpAndSettle();
    expect(find.byType(CartScreen), findsOneWidget);
    await tester.tap(find.byTooltip('زیات کړه'));
    await tester.pumpAndSettle();
    expect(find.text('280 AFN'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add)).onPressed, isNull);
  });

  testWidgets('photo zoom resets on navigation', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PhotoViewer(
      urls: const ['first','second'], initial: 0, name: 'Watch',
      imageBuilder: (url) => Center(child: Text(url)))));
    await tester.tap(find.text('first'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    final controller = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));
    await tester.tap(find.byTooltip('بل عکس'));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    expect(controller.value.getMaxScaleOnAxis(), 1);
  });
}
