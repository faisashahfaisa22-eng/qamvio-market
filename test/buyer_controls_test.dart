import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:qamvio_market/main.dart';
import 'package:qamvio_market/state/cart_store.dart';
import 'package:qamvio_market/widgets/buyer_controls.dart';

void main() {
  testWidgets('Compact RTL card and basket share quantity and stock limit',
      (tester) async {
    final cart = CartStore();
    addTearDown(cart.dispose);
    var opened = false;
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: cart,
        child: MaterialApp(
            home: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                  bottomNavigationBar:
                      BasketShortcut(open: () => opened = true),
                  body: const SizedBox(
                      width: 144,
                      height: 336,
                      child: ProductCard(product: {
                        'id': 'p',
                        'shop_id': 's',
                        'price': 150,
                        'stock_qty': 2,
                        'name': 'شین چای'
                      })),
                )))));
    await tester.tap(find.byTooltip('ټوکرۍ ته زیات کړه'));
    await tester.pumpAndSettle();
    expect(find.text('ټوکرۍ وګوره (1)'), findsOneWidget);
    await tester.tap(find.byTooltip('زیات کړه'));
    await tester.pumpAndSettle();
    expect(find.text('300 AFN'), findsOneWidget);
    expect(
        tester
            .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.add_rounded))
            .onPressed,
        isNull);
    await tester.tap(find.text('ټوکرۍ وګوره (2)'));
    expect(opened, isTrue);
    await tester.tap(find.byTooltip('کم کړه'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('لرې کړه'));
    await tester.pumpAndSettle();
    expect(cart.count, 0);
    expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
