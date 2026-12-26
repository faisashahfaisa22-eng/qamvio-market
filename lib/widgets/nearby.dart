part of '../main.dart';

double? shopDistanceKm(CheckoutFix fix, Product shop) {
  final lat = shop['lat'], lng = shop['lng'];
  if (lat is! num || lng is! num || !lat.isFinite || !lng.isFinite ||
      lat.abs() > 90 || lng.abs() > 180) return null;
  const rad = math.pi / 180;
  final a = math.sin((lat - fix.lat) * rad / 2);
  final b = math.sin((lng - fix.lng) * rad / 2);
  final h = a*a + math.cos(fix.lat*rad) * math.cos(lat*rad) * b*b;
  return 12742 * math.asin(math.sqrt(h.clamp(0, 1)));
}

class _Nearby extends StatefulWidget {
  const _Nearby(this.lite);
  final bool lite;
  @override
  State<_Nearby> createState() => _NearbyState();
}

class _NearbyState extends State<_Nearby> {
  late Future<List<Product>> result = shops();

  Future<List<Product>> shops() async {
    final fix = await CheckoutGps.locate();
    if (!mounted) return [];
    // Use a coarse box, never send or persist the precise fix.
    final x = fix.lat.floor(), y = fix.lng.floor();
    final rows = await supabase.from('shops').select('id,name,lat,lng')
        .eq('status', 'approved').gte('lat', x-1).lte('lat', x+2)
        .gte('lng', y-1).lte('lng', y+2).order('id').limit(500);
    final nearby = <Product>[];
    for (final shop in rows) {
      final km = shopDistanceKm(fix, shop);
      if (km != null && km <= 20) nearby.add({...shop, 'km': km});
    }
    nearby.sort((a,b) => (a['km'] as double).compareTo(b['km'] as double));
    return nearby;
  }

  Future<void> showShop(Product shop) async {
    final products = supabase.from('products')
        .select('id,shop_id,category_id,name,description,unit,price,regular_price,stock_qty,weight_kg,is_listed,updated_at,deleted_at,product_images(url,sort_order)')
        .eq('shop_id', shop['id'].toString()).eq('is_listed', true)
        .isFilter('deleted_at', null).gte('stock_qty', 1)
        .order('updated_at', ascending: false).limit(24);
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(shop['name'].toString())),
      body: FutureBuilder<List<Product>>(future: products, builder: (context, state) {
        if (state.hasError) return const Center(child: Text('توکي ونه لوستل شول.'));
        if (!state.hasData) return const Center(child: CircularProgressIndicator());
        if (state.data!.isEmpty) return const Center(child: Text('موجود توکي نشته.'));
        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: (MediaQuery.sizeOf(context).width / 168).floor().clamp(1,5).toInt(),
            mainAxisExtent: 246 + MediaQuery.textScalerOf(context).scale(86)),
          itemCount: state.data!.length,
          itemBuilder: (_, i) => ProductCard(product: state.data![i], hideImage: widget.lite),
        );
      }),
    )));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('نږدې دوکانونه • ۲۰ کیلومتره')),
    body: FutureBuilder<List<Product>>(future: result, builder: (_, state) {
      if (state.hasError) {
        final error = state.error;
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(error is PlatformException ? CheckoutGps.message(error.code) : 'دوکانونه ونه لوستل شول.'),
          TextButton(onPressed: () => setState(() => result = shops()), child: const Text('بیا هڅه')),
        ]));
      }
      if (!state.hasData) return const Center(child: CircularProgressIndicator());
      if (state.data!.isEmpty) return const Center(child: Text('نږدې دوکان ونه موندل شو.'));
      return ListView.builder(itemCount: state.data!.length, itemBuilder: (_, i) {
        final shop = state.data![i];
        return ListTile(leading: const Icon(Icons.storefront),
          title: Text(shop['name'].toString()),
          subtitle: Text('${shop['km'].toStringAsFixed(1)} km • مستقیم واټن'),
          onTap: () => showShop(shop));
      });
    }),
  );
}
