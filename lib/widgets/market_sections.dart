import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../state/catalog.dart';

class MarketSections extends StatelessWidget {
  const MarketSections({super.key, required this.products, required this.categories,
    required this.offers, required this.openProduct, required this.openCategory,
    required this.showAll, required this.showOffers});

  final List<Product> products, categories, offers;
  final ValueChanged<Product> openProduct;
  final ValueChanged<String> openCategory;
  final VoidCallback showAll, showOffers;

  @override
  Widget build(BuildContext context) {
    final names = {for (final c in categories)
      c['id']: c['name_ps'] ?? c['name_en']};
    final available = products.where((p) => (p['stock_qty'] ?? 0) >= 1);
    final examples = <String, Product>{};
    for (final p in available) {
      final id = p['category_id'];
      if (id is String && names[id] != null) {
        examples.putIfAbsent(id, () => p);
      }
    }
    final discounts = offers.where((p) => (p['stock_qty'] ?? 0) >= 1 &&
      p['regular_price'] is num && p['price'] is num && p['regular_price'] > p['price']);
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
            _Tile(p, p['name'].toString(), () => openProduct(p), prices: true, offer: true),
        ]),
    ]);
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf(this.title, this.open, this.tiles);
  final String title;
  final VoidCallback open;
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(onTap: open, child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w900))),
          const Icon(Icons.arrow_forward_ios_rounded, size: 20),
        ]))),
      LayoutBuilder(builder: (_, box) => Wrap(spacing: 10, runSpacing: 14, children: [
        for (final tile in tiles)
          SizedBox(width: (box.maxWidth - 10) / 2, child: tile),
      ])),
    ]));
}

class _Tile extends StatelessWidget {
  const _Tile(this.item, this.label, this.open, {this.prices = false, this.offer = false});
  final Product item;
  final String label;
  final VoidCallback open;
  final bool prices, offer;

  @override
  Widget build(BuildContext context) {
    final photos = item['product_images'];
    final url = photos is List && photos.isNotEmpty ? photos.first['url']?.toString() : null;
    final theme = Theme.of(context);
    const fallback = Center(child: Icon(Icons.image_outlined, size: 40));
    return InkWell(onTap: open, borderRadius: BorderRadius.circular(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(aspectRatio: 1, child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(color: theme.colorScheme.surfaceContainerHighest,
            child: url == null || url.isEmpty ? fallback : CachedNetworkImage(imageUrl: url,
              memCacheWidth: (MediaQuery.sizeOf(context).width *
                  MediaQuery.devicePixelRatioOf(context) / 2).round().clamp(120, 480).toInt(),
              maxWidthDiskCache: 480,
              maxHeightDiskCache: 480,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              fit: BoxFit.contain,
              placeholder: (_, __) => fallback,
              errorWidget: (_, __, ___) => fallback)))),
        const SizedBox(height: 5),
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
        if (prices) Wrap(spacing: 8, children: [
          Text("${item['price']} AFN", textDirection: TextDirection.ltr,
            style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)),
          if (offer) Text("${item['regular_price']} AFN", textDirection: TextDirection.ltr,
            style: const TextStyle(decoration: TextDecoration.lineThrough)),
        ]),
      ]));
  }
}
