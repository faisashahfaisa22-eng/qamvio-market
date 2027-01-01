import 'package:flutter/material.dart';
import '../state/catalog.dart';

class MarketSections extends StatelessWidget {
  const MarketSections(
      {super.key,
      required this.products,
      required this.categories,
      required this.offers,
      required this.openProduct,
      required this.openCategory,
      required this.showAll,
      required this.showOffers});

  final List<Product> products, categories, offers;
  final ValueChanged<Product> openProduct;
  final ValueChanged<String> openCategory;
  final VoidCallback showAll, showOffers;

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final c in categories) c['id']: c['name_ps'] ?? c['name_en']
    };
    final available = products.where((p) => (p['stock_qty'] ?? 0) >= 1);
    final examples = <String, Product>{};
    for (final p in available) {
      final id = p['category_id'];
      if (id is String && names[id] != null) {
        examples.putIfAbsent(id, () => p);
      }
    }
    final discounts = offers.where((p) =>
        (p['stock_qty'] ?? 0) >= 1 &&
        p['regular_price'] is num &&
        p['price'] is num &&
        p['regular_price'] > p['price']);
    return Column(children: [
      if (examples.length > 1)
        _Shelf('د کټګوریو نوي توکي', showAll, [
          for (final e in examples.entries.take(4))
            _Tile(e.value, names[e.key].toString(), () => openCategory(e.key)),
        ])
      else if (available.length > 1)
        _Shelf('نوي توکي', showAll, [
          for (final p in available.take(4))
            _Tile(p, p['name'].toString(), () => openProduct(p), prices: true),
        ]),
      if (discounts.isNotEmpty)
        _Shelf('په تخفیف کې توکي', showOffers, [
          for (final p in discounts.take(4))
            _Tile(p, p['name'].toString(), () => openProduct(p),
                prices: true, offer: true),
        ]),
    ]);
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf(this.title, this.open, this.tiles);
  final String title;
  final VoidCallback open;
  final List<_Tile> tiles;
  @override
  Widget build(BuildContext context) {
    final featured = tiles.first.offer;
    final theme = Theme.of(context);
    return Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: featured
            ? const EdgeInsets.fromLTRB(12, 4, 12, 12)
            : EdgeInsets.zero,
        decoration: featured
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [Color(0xff07594c), Color(0xff122841)]))
            : null,
        child: Column(children: [
          InkWell(
              onTap: open,
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Row(children: [
                    Icon(
                        featured
                            ? Icons.local_offer_rounded
                            : Icons.grid_view_rounded,
                        color: featured
                            ? const Color(0xffffd783)
                            : theme.colorScheme.primary,
                        size: 21),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(title,
                            style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: featured ? Colors.white : null))),
                    Text('ټول',
                        style: TextStyle(
                            color: featured
                                ? const Color(0xffffe4a4)
                                : theme.colorScheme.primary,
                            fontWeight: FontWeight.bold)),
                    Icon(Icons.arrow_forward_rounded,
                        size: 18,
                        color: featured
                            ? const Color(0xffffe4a4)
                            : theme.colorScheme.primary),
                  ]))),
          LayoutBuilder(builder: (_, box) {
            final columns = featured
                ? 1
                : box.maxWidth >= 680
                    ? 4
                    : 2;
            return Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final tile in tiles)
                    SizedBox(
                        width: (box.maxWidth - 10 * (columns - 1)) / columns,
                        child: tile)
                ]));
          }),
        ]));
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.item, this.label, this.open,
      {this.prices = false, this.offer = false});
  final Product item;
  final String label;
  final VoidCallback open;
  final bool prices, offer;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final photos = item['product_images'];
    final url = photos is List && photos.isNotEmpty
        ? photos.first['url']?.toString()
        : null;
    final fallback = Icon(Icons.storefront_outlined, color: colors.primary);
    final picture = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
            color: colors.surfaceContainerLow,
            child: url == null || url.isEmpty
                ? fallback
                : Image.network(url,
                    cacheWidth: 280,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => fallback)));
    final copy = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          if (prices)
            Wrap(spacing: 8, children: [
              Text("${item['price']} AFN",
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                      color: colors.primary, fontWeight: FontWeight.w900)),
              if (offer)
                Text("${item['regular_price']} AFN",
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                        decoration: TextDecoration.lineThrough,
                        color: colors.onSurfaceVariant)),
            ]),
        ]);
    return Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: open,
            child: Padding(
                padding: const EdgeInsets.all(8),
                child: prices && !offer
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                            SizedBox(height: 92, child: picture),
                            const SizedBox(height: 6),
                            copy
                          ])
                    : Row(children: [
                        SizedBox.square(
                            dimension: offer ? 78 : 48, child: picture),
                        const SizedBox(width: 8),
                        Expanded(child: copy),
                        if (offer)
                          Icon(Icons.chevron_right_rounded,
                              color: colors.primary),
                      ]))));
  }
}
