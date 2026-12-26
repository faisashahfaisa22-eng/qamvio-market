import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:qamvio_market/main.dart';
import 'package:qamvio_market/state/cart_store.dart';

void main() {
  testWidgets('offline product cannot open details or add to cart', (tester) async {
    final cart = CartStore();
    addTearDown(cart.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: cart,
      child: MaterialApp(home: Scaffold(body: Center(child: SizedBox(
        width: 165, height: 332,
        child: ProductCard(readOnly: true, product: {
          'id': 'offline', 'name': 'Cached watch', 'shop_id': 'shop',
          'price': 3000, 'stock_qty': 3, 'product_images': [],
        }),
      )))),
    ));
    await tester.tap(find.text('Cached watch'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailsScreen), findsNothing);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add_rounded)).onPressed, isNull);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'تفصیل وګوره')).onPressed, isNull);
    expect(cart.count, 0);
  });

  for (final stock in [0, 3]) {
    testWidgets('Product opens from image, name and details with stock $stock',
        (tester) async {
      final cart = CartStore();
      addTearDown(cart.dispose);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
          home: Scaffold(body: Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(width: 165, height: 332, child: ProductCard(product: {
              'id': 'watch', 'name': 'No hand Watch', 'shop_id': 'shop',
              'description': 'Watch details', 'price': 3900, 'stock_qty': stock,
              'unit': 'piece', 'product_images': [],
            })),
          )),
        ),
      ));
      for (final target in [
        find.byIcon(Icons.shopping_bag_outlined),
        find.text('No hand Watch'),
        find.text('تفصیل وګوره'),
      ]) {
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.byType(ProductDetailsScreen), findsOneWidget);
        expect(find.text('د محصول تفصیل'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0, -700));
        await tester.pumpAndSettle();
        expect(find.text('Watch details'), findsOneWidget);
        expect(find.text('3900 AFN'), findsOneWidget);
        expect(find.text(stock == 0 ? 'محصول خلاص شوی' : 'ټوکرۍ ته اضافه کړه'), findsOneWidget);
        expect(cart.count, 0);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      if (stock > 0) {
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pump();
        expect(cart.count, 1);
        expect(find.byType(ProductDetailsScreen), findsNothing);
      }
    });
  }
}
