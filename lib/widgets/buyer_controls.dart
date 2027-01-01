import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/cart_store.dart';
import '../state/catalog.dart';

class BasketShortcut extends StatelessWidget {
  const BasketShortcut({super.key, required this.open});
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartStore?>();
    if (cart == null ||
        cart.count == 0 ||
        MediaQuery.viewInsetsOf(context).bottom > 0)
      return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: FilledButton(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18))),
            onPressed: open,
            child: Row(children: [
              const Icon(Icons.shopping_bag_outlined),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('ټوکرۍ وګوره (${cart.count})',
                      style: const TextStyle(fontWeight: FontWeight.w700))),
              Flexible(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('${cart.total} AFN',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 17)))),
              const SizedBox(width: 6),
              const Icon(Icons.arrow_forward_rounded, size: 20),
            ])));
  }
}

class ProductActions extends StatelessWidget {
  const ProductActions(
      {super.key,
      required this.product,
      required this.add,
      required this.details});
  final Product product;
  final VoidCallback add, details;
  @override
  Widget build(BuildContext context) {
    final id = product['id'].toString();
    final count =
        context.select<CartStore?, int>((cart) => cart?.quantity(id) ?? 0);
    final stock = (product['stock_qty'] as num?)?.floor() ?? 0;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
        padding: const EdgeInsets.fromLTRB(9, 0, 9, 8),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: FittedBox(
                    alignment: AlignmentDirectional.centerStart,
                    fit: BoxFit.scaleDown,
                    child: Text("${product['price']} AFN",
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                            fontSize: 18,
                            color: scheme.primary,
                            fontWeight: FontWeight.w900)))),
            if (count == 0)
              IconButton.filled(
                  tooltip: stock <= 0 ? 'خلاص شوی' : 'ټوکرۍ ته زیات کړه',
                  onPressed: stock <= 0 ? null : add,
                  icon: Icon(stock <= 0
                      ? Icons.remove_shopping_cart_outlined
                      : Icons.add_rounded)),
          ]),
          if (count == 0)
            TextButton(
                style: TextButton.styleFrom(
                    backgroundColor: scheme.primaryContainer,
                    foregroundColor: scheme.onPrimaryContainer,
                    minimumSize: const Size.fromHeight(44)),
                onPressed: details,
                child: const FittedBox(
                    fit: BoxFit.scaleDown, child: Text('تفصیل وګوره')))
          else ...[
            const SizedBox(height: 8),
            DecoratedBox(
                decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(18)),
                child: Row(children: [
                  IconButton(
                      tooltip: 'زیات کړه',
                      onPressed: count >= stock ? null : add,
                      icon: const Icon(Icons.add_rounded)),
                  Expanded(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('$count',
                              style: TextStyle(
                                  color: scheme.onPrimaryContainer,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold)))),
                  IconButton(
                      tooltip: count == 1 ? 'لرې کړه' : 'کم کړه',
                      onPressed: () =>
                          context.read<CartStore>().changeQty(id, -1),
                      icon: Icon(count == 1
                          ? Icons.delete_outline_rounded
                          : Icons.remove_rounded)),
                ])),
          ],
        ]));
  }
}

class BasketPhoto extends StatelessWidget {
  const BasketPhoto(this.product, {super.key});
  final Product product;
  @override
  Widget build(BuildContext context) {
    final images = product['product_images'];
    final url = images is List && images.isNotEmpty
        ? images.first['url']?.toString()
        : null;
    const fallback = Icon(Icons.shopping_bag_outlined);
    return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox.square(
            dimension: 64,
            child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: url == null || url.isEmpty
                    ? fallback
                    : Image.network(url,
                        cacheWidth: 180,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => fallback))));
  }
}
