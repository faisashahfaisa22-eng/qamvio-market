import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef DirectoryRow = Map<String, dynamic>;

List<DirectoryRow> filterDirectoryShops(
  List<DirectoryRow> shops,
  String query,
) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return List<DirectoryRow>.from(shops);
  return shops.where((shop) {
    final searchable = [
      shop['name'],
      shop['district'],
      shop['description'],
    ].map((value) => value?.toString().toLowerCase() ?? '').join(' ');
    return searchable.contains(needle);
  }).toList();
}

List<DirectoryRow> filterDirectoryProducts({
  required List<DirectoryRow> products,
  required List<DirectoryRow> shops,
  required String query,
  String? shopId,
  String? categoryId,
}) {
  final needle = query.trim().toLowerCase();
  final shopNames = {
    for (final shop in shops)
      shop['id'].toString(): shop['name']?.toString() ?? '',
  };
  return products.where((product) {
    if (shopId != null && product['shop_id'].toString() != shopId) {
      return false;
    }
    if (categoryId != null && product['category_id']?.toString() != categoryId) {
      return false;
    }
    if (needle.isEmpty) return true;
    final shopName = shopNames[product['shop_id'].toString()] ?? '';
    final searchable = [
      product['name'],
      product['description'],
      shopName,
    ].map((value) => value?.toString().toLowerCase() ?? '').join(' ');
    return searchable.contains(needle);
  }).toList();
}

class _SellerMarketDirectoryData {
  const _SellerMarketDirectoryData({
    required this.shops,
    required this.products,
    required this.categories,
  });

  final List<DirectoryRow> shops;
  final List<DirectoryRow> products;
  final List<DirectoryRow> categories;
}

class SellerMarketDirectoryScreen extends StatefulWidget {
  const SellerMarketDirectoryScreen({super.key});

  @override
  State<SellerMarketDirectoryScreen> createState() =>
      _SellerMarketDirectoryScreenState();
}

class _SellerMarketDirectoryScreenState
    extends State<SellerMarketDirectoryScreen> {
  final searchController = TextEditingController();
  late Future<_SellerMarketDirectoryData> directory;
  int selectedSection = 0;
  String? selectedShopId;
  String? selectedCategoryId;

  @override
  void initState() {
    super.initState();
    directory = loadDirectory();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<_SellerMarketDirectoryData> loadDirectory() async {
    final client = Supabase.instance.client;
    // Public catalogue reads only: RLS limits this to approved shops and
    // products that are listed and not soft-deleted. Fetch in pages so the
    // directory does not silently stop at the first API response page.
    final shops = <DirectoryRow>[];
    for (var offset = 0;; offset += 500) {
      final page = await client
          .from('shops')
          .select('id,name,description,logo_url,district,created_at')
          .eq('status', 'approved')
          .order('created_at', ascending: false)
          .range(offset, offset + 499);
      shops.addAll(List<DirectoryRow>.from(page));
      if (page.length < 500) break;
    }

    final products = <DirectoryRow>[];
    for (var offset = 0;; offset += 500) {
      final page = await client
          .from('products')
          .select(
            'id,shop_id,category_id,name,description,unit,price,stock_qty,weight_kg,updated_at,product_images(url,sort_order)',
          )
          .eq('is_listed', true)
          .order('updated_at', ascending: false)
          .range(offset, offset + 499);
      products.addAll(List<DirectoryRow>.from(page));
      if (page.length < 500) break;
    }

    final categoryRows = await client
        .from('categories')
        .select('id,name_en,name_ps,name_fa')
        .eq('is_active', true)
        .order('name_en');

    return _SellerMarketDirectoryData(
      shops: shops,
      products: products,
      categories: List<DirectoryRow>.from(categoryRows),
    );
  }

  Future<void> refreshDirectory() async {
    final next = loadDirectory();
    setState(() => directory = next);
    try {
      await next;
    } catch (_) {
      // The FutureBuilder below displays the error and retry action.
    }
  }

  String categoryLabel(DirectoryRow category) {
    for (final key in ['name_ps', 'name_fa', 'name_en']) {
      final value = category[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return 'کټګوري';
  }

  String shopName(List<DirectoryRow> shops, String? id) {
    for (final shop in shops) {
      if (shop['id'].toString() == id) {
        return shop['name']?.toString() ?? 'دوکان';
      }
    }
    return 'دوکان';
  }

  String productImage(DirectoryRow product) {
    final images = product['product_images'];
    if (images is List && images.isNotEmpty && images.first is Map) {
      return (images.first as Map)['url']?.toString() ?? '';
    }
    return '';
  }

  void showProductDetails(DirectoryRow product, List<DirectoryRow> shops) {
    final description = product['description']?.toString().trim() ?? '';
    final price = (product['price'] as num?)?.toInt() ?? 0;
    final stock = (product['stock_qty'] as num?)?.toString() ?? '0';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product['name']?.toString() ?? 'محصول',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text('دوکان: ${shopName(shops, product['shop_id']?.toString())}'),
              const SizedBox(height: 6),
              Text('بیه: $price AFN',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('موجودي: $stock'),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(description),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('بندول'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildShopList(_SellerMarketDirectoryData data) {
    final shops = filterDirectoryShops(data.shops, searchController.text);
    if (shops.isEmpty) {
      return const _DirectoryEmptyState(
        message: 'د لټون له مخې کوم فعال دوکان ونه موندل شو.',
      );
    }
    return Column(
      children: shops.map((shop) {
        final id = shop['id'].toString();
        final count = data.products
            .where((product) => product['shop_id'].toString() == id)
            .length;
        final logo = shop['logo_url']?.toString() ?? '';
        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 8,
            ),
            leading: _DirectoryImage(url: logo, size: 54, shop: true),
            title: Text(
              shop['name']?.toString() ?? 'بې نومه دوکان',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                shop['district']?.toString() ?? '',
                '$count محصولات',
              ].where((value) => value.isNotEmpty).join(' · '),
            ),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () => setState(() {
              selectedSection = 1;
              selectedShopId = id;
              selectedCategoryId = null;
            }),
          ),
        );
      }).toList(),
    );
  }

  Widget buildProductList(_SellerMarketDirectoryData data) {
    final products = filterDirectoryProducts(
      products: data.products,
      shops: data.shops,
      query: searchController.text,
      shopId: selectedShopId,
      categoryId: selectedCategoryId,
    );
    if (products.isEmpty) {
      return const _DirectoryEmptyState(
        message: 'په دې لټون یا کټګورۍ کې محصول نشته.',
      );
    }
    return Column(
      children: products.map((product) {
        final price = (product['price'] as num?)?.toInt() ?? 0;
        final stock = (product['stock_qty'] as num?)?.toString() ?? '0';
        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 6,
            ),
            leading: _DirectoryImage(url: productImage(product), size: 64),
            title: Text(
              product['name']?.toString() ?? 'محصول',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${shopName(data.shops, product['shop_id']?.toString())}\nموجودي: $stock',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            isThreeLine: true,
            trailing: Text(
              '$price AFN',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            onTap: () => showProductDetails(product, data.shops),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('د QAMVIO بازار'),
        actions: [
          IconButton(
            tooltip: 'تازه کول',
            onPressed: refreshDirectory,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<_SellerMarketDirectoryData>(
        future: directory,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _DirectoryErrorState(
              onRetry: refreshDirectory,
            );
          }
          final data = snapshot.data!;
          return RefreshIndicator(
            onRefresh: refreshDirectory,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'فعال دوکانونه او د هغوی عام محصولات',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _DirectoryMetric(
                        label: 'فعال دوکانونه',
                        value: '${data.shops.length}',
                        icon: Icons.storefront_outlined,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DirectoryMetric(
                        label: 'لیست شوي محصولات',
                        value: '${data.products.length}',
                        icon: Icons.inventory_2_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'د دوکان یا محصول نوم ولټوه',
                    suffixIcon: searchController.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.clear),
                          ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('دوکانونه (${data.shops.length})'),
                      selected: selectedSection == 0,
                      onSelected: (_) => setState(() {
                        selectedSection = 0;
                        selectedShopId = null;
                      }),
                    ),
                    ChoiceChip(
                      label: Text('محصولات (${data.products.length})'),
                      selected: selectedSection == 1,
                      onSelected: (_) => setState(() {
                        selectedSection = 1;
                        selectedShopId = null;
                      }),
                    ),
                  ],
                ),
                if (selectedSection == 1) ...[
                  if (selectedShopId != null) ...[
                    const SizedBox(height: 8),
                    InputChip(
                      label: Text(
                        shopName(data.shops, selectedShopId),
                      ),
                      onDeleted: () => setState(() => selectedShopId = null),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: const Text('ټولې کټګورۍ'),
                        selected: selectedCategoryId == null,
                        onSelected: (_) =>
                            setState(() => selectedCategoryId = null),
                      ),
                      ...data.categories.map(
                        (category) => ChoiceChip(
                          label: Text(categoryLabel(category)),
                          selected: selectedCategoryId ==
                              category['id']?.toString(),
                          onSelected: (_) => setState(() {
                            final id = category['id']?.toString();
                            selectedCategoryId =
                                selectedCategoryId == id ? null : id;
                          }),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                if (selectedSection == 0)
                  buildShopList(data)
                else
                  buildProductList(data),
              ],
            ),
          );
        },
      ),
    );
  }
}

class SellerMarketDirectoryPreview extends StatefulWidget {
  const SellerMarketDirectoryPreview({super.key});

  @override
  State<SellerMarketDirectoryPreview> createState() =>
      _SellerMarketDirectoryPreviewState();
}

class _SellerMarketDirectoryPreviewState
    extends State<SellerMarketDirectoryPreview> {
  late Future<Map<String, List<DirectoryRow>>> preview;

  @override
  void initState() {
    super.initState();
    preview = loadPreview();
  }

  Future<Map<String, List<DirectoryRow>>> loadPreview() async {
    final client = Supabase.instance.client;
    final shops = await client
        .from('shops')
        .select('id,name,logo_url,district,created_at')
        .eq('status', 'approved')
        .order('created_at', ascending: false)
        .limit(4);
    final productRows = <DirectoryRow>[];
    final shopIds = shops.map((shop) => shop['id'].toString()).toList();
    if (shopIds.isNotEmpty) {
      final products = await client
          .from('products')
          .select('id,shop_id,name,price,updated_at')
          .inFilter('shop_id', shopIds)
          .eq('is_listed', true)
          .order('updated_at', ascending: false)
          .limit(4);
      productRows.addAll(List<DirectoryRow>.from(products));
    }
    return {
      'shops': List<DirectoryRow>.from(shops),
      'products': productRows,
    };
  }

  String nameForShop(List<DirectoryRow> shops, String? id) {
    for (final shop in shops) {
      if (shop['id'].toString() == id) {
        return shop['name']?.toString() ?? 'دوکان';
      }
    }
    return 'دوکان';
  }

  void openDirectory() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SellerMarketDirectoryScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: FutureBuilder<Map<String, List<DirectoryRow>>>(
          future: preview,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(18),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('د بازار معلومات اوس نه ښکاري.'),
                  TextButton(
                    onPressed: () => setState(() => preview = loadPreview()),
                    child: const Text('بیا هڅه وکړه'),
                  ),
                ],
              );
            }
            final data = snapshot.data!;
            final shops = data['shops']!;
            final products = data['products']!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'د QAMVIO د بازار دوکانونه',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: openDirectory,
                      child: const Text('ټول وګوره'),
                    ),
                  ],
                ),
                if (shops.isEmpty)
                  const Text('تر اوسه فعال دوکانونه نشته.')
                else
                  ...shops.map(
                    (shop) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.storefront_outlined),
                      title: Text(shop['name']?.toString() ?? 'دوکان'),
                      subtitle: Text(shop['district']?.toString() ?? ''),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: openDirectory,
                    ),
                  ),
                const Divider(),
                const Text(
                  'وروستي لیست شوي محصولات',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                if (products.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('تر اوسه عام محصولات نه دي لیست شوي.'),
                  )
                else
                  ...products.map(
                    (product) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: Text(product['name']?.toString() ?? 'محصول'),
                      subtitle: Text(
                        nameForShop(shops, product['shop_id']?.toString()),
                      ),
                      trailing: Text(
                        '${(product['price'] as num?)?.toInt() ?? 0} AFN',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onTap: openDirectory,
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: openDirectory,
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('ټول دوکانونه او محصولات'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DirectoryImage extends StatelessWidget {
  const _DirectoryImage({
    required this.url,
    required this.size,
    this.shop = false,
  });

  final String url;
  final double size;
  final bool shop;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        shop ? Icons.storefront_outlined : Icons.image_outlined,
        size: 28,
      ),
    );
    if (url.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: fallback,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

class _DirectoryMetric extends StatelessWidget {
  const _DirectoryMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 8),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _DirectoryEmptyState extends StatelessWidget {
  const _DirectoryEmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(message, textAlign: TextAlign.center),
        ),
      );
}

class _DirectoryErrorState extends StatelessWidget {
  const _DirectoryErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 48),
              const SizedBox(height: 12),
              const Text(
                'د بازار معلومات لوډ نه شول. انټرنېټ وګوره او بیا هڅه وکړه.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onRetry,
                child: const Text('بیا هڅه وکړه'),
              ),
            ],
          ),
        ),
      );
}
