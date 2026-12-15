import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    anonKey: AppConfig.supabasePublishableKey,
  );
  runApp(ChangeNotifierProvider(
    create: (_) => CartStore(),
    child: const QamvioApp(),
  ));
}

final supabase = Supabase.instance.client;

class CartStore extends ChangeNotifier {
  final Map<String, Map<String, dynamic>> _items = {};
  List<Map<String, dynamic>> get items => _items.values.toList();
  int get count => _items.values.fold(0, (n, p) => n + (p['qty'] as int));
  int get total => _items.values.fold(0, (n, p) =>
      n + ((p['price'] as num).toInt() * (p['qty'] as int)));

  bool add(Map<String, dynamic> product) {
    if (_items.isNotEmpty &&
        _items.values.first['shop_id'] != product['shop_id']) {
      return false;
    }
    final id = product['id'].toString();
    if (_items.containsKey(id)) {
      _items[id]!['qty'] = (_items[id]!['qty'] as int) + 1;
    } else {
      _items[id] = {...product, 'qty': 1};
    }
    notifyListeners();
    return true;
  }

  void changeQty(String id, int delta) {
    if (!_items.containsKey(id)) return;
    final next = (_items[id]!['qty'] as int) + delta;
    if (next <= 0) {
      _items.remove(id);
    } else {
      _items[id]!['qty'] = next;
    }
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
}

class QamvioApp extends StatelessWidget {
  const QamvioApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'QAMVIO MARKET',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B52)),
      scaffoldBackgroundColor: const Color(0xFFF7F9F8),
    ),
    builder: (context, child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: const AuthGate(),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: supabase.auth.onAuthStateChange,
    builder: (context, snapshot) => supabase.auth.currentSession == null
        ? const EmailAuthScreen()
        : const MarketShell(),
  );
}

class EmailAuthScreen extends StatefulWidget {
  const EmailAuthScreen({super.key});

  @override
  State<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends State<EmailAuthScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool isRegister = false;
  bool busy = false;
  bool waitingForVerification = false;
  String? message;
  String? error;

  Future<void> submit() async {
    FocusScope.of(context).unfocus();
    final address = email.text.trim().toLowerCase();
    final secret = password.text;
    if (address.isEmpty || !address.contains('@')) {
      setState(() => error = 'مهرباني وکړئ صحیح ایمیل ولیکئ.');
      return;
    }
    if (secret.isEmpty) {
      setState(() => error = 'مهرباني وکړئ پاسورډ ولیکئ.');
      return;
    }
    final strongPassword = secret.length >= 8 &&
        RegExp(r'[a-z]').hasMatch(secret) &&
        RegExp(r'[A-Z]').hasMatch(secret) &&
        RegExp(r'[0-9]').hasMatch(secret) &&
        RegExp(r'[^A-Za-z0-9]').hasMatch(secret);
    if (isRegister && !strongPassword) {
      setState(() => error =
          'قوي پاسورډ وکاروئ: لږ تر لږه ۸ توري، یو غټ حرف، یو کوچنی حرف، یوه شمېره او یو نښه لکه @ یا #.');
      return;
    }

    setState(() { busy = true; error = null; message = null; });
    try {
      if (isRegister) {
        final response = await supabase.auth.signUp(
          email: address,
          password: secret,
          emailRedirectTo: AppConfig.authRedirectUrl,
        );
        if (response.session == null) {
          setState(() {
            waitingForVerification = true;
            message = 'د تایید لینک ستا ایمیل ته ولېږل شو. خپل Inbox یا Spam وګوره، لینک خلاص کړه، بیا Login وکړه.';
          });
        } else {
          setState(() => message = 'حساب جوړ شو.');
        }
      } else {
        await supabase.auth.signInWithPassword(
          email: address,
          password: secret,
        );
      }
    } on AuthException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'اوس مهال غوښتنه بشپړه نه شوه. بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resendVerification() async {
    final address = email.text.trim().toLowerCase();
    if (address.isEmpty) return;
    setState(() { busy = true; error = null; message = null; });
    try {
      await supabase.auth.resend(
        type: OtpType.signup,
        email: address,
        emailRedirectTo: AppConfig.authRedirectUrl,
      );
      setState(() => message = 'د تایید لینک بیا ولېږل شو. خپل ایمیل وګوره.');
    } on AuthException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'د تایید لینک بیا لېږل ناکام شول.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.storefront_rounded, size: 72, color: Color(0xFF176B52)),
              const SizedBox(height: 16),
              const Text('QAMVIO MARKET',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
              const SizedBox(height: 28),
              Text(
                waitingForVerification
                    ? 'ایمیل تایید کړه'
                    : (isRegister ? 'نوی حساب جوړ کړه' : 'خپل حساب ته داخل شه'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              if (!waitingForVerification) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(busy ? 'لږ صبر وکړئ...' : (isRegister ? 'حساب جوړ کړه' : 'Login')),
                ),
                TextButton(
                  onPressed: busy ? null : () => setState(() {
                    isRegister = !isRegister;
                    error = null;
                    message = null;
                  }),
                  child: Text(isRegister
                      ? 'حساب لرې؟ Login وکړه'
                      : 'نوی کارن یې؟ حساب جوړ کړه'),
                ),
              ] else ...[
                const SizedBox(height: 14),
                FilledButton.tonal(
                  onPressed: busy ? null : resendVerification,
                  child: Text(busy ? 'لږ صبر وکړئ...' : 'د تایید لینک بیا ولېږه'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    waitingForVerification = false;
                    isRegister = false;
                    message = null;
                    error = null;
                  }),
                  child: const Text('بېرته Login ته لاړ شه'),
                ),
              ],
              if (message != null) Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(message!, style: const TextStyle(color: Color(0xFF176B52))),
              ),
              if (error != null) Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
              const SizedBox(height: 12),
              const Text(
                'د امنیت لپاره د نوي حساب ایمیل باید تایید شي. د تایید تر بشپړېدو Login نشې کولای.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class MarketShell extends StatefulWidget {
  const MarketShell({super.key});

  @override
  State<MarketShell> createState() => _MarketShellState();
}

class _MarketShellState extends State<MarketShell> {
  int index = 0;
  @override
  Widget build(BuildContext context) {
    final count = context.watch<CartStore>().count;
    final pages = const [HomeScreen(), CategoriesScreen(), CartScreen(), ProfileScreen()];
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (v) => setState(() => index = v),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), label: 'کور'),
          const NavigationDestination(icon: Icon(Icons.category_outlined), label: 'کټګورۍ'),
          NavigationDestination(
            icon: Badge(isLabelVisible: count > 0, label: Text('$count'),
              child: const Icon(Icons.shopping_cart_outlined)), label: 'ټوکرۍ'),
          const NavigationDestination(icon: Icon(Icons.person_outline), label: 'حساب'),
        ],
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<Map<String, dynamic>>> products;
  late Future<List<Map<String, dynamic>>> categories;
  String search = '';

  Future<List<Map<String, dynamic>>> loadProducts() async {
    final rows = await supabase.from('products')
      .select('id,shop_id,category_id,name,description,unit,price,stock_qty,is_listed,updated_at,deleted_at,product_images(url)')
      .eq('is_listed', true).order('updated_at', ascending: false).limit(60);
    return List<Map<String, dynamic>>.from(rows)
      .where((p) => p['deleted_at'] == null).toList();
  }

  Future<List<Map<String, dynamic>>> loadCategories() async {
    final rows = await supabase.from('categories')
      .select('id,name_en,name_ps,name_fa,name_ur,is_active')
      .eq('is_active', true).order('name_en');
    return List<Map<String, dynamic>>.from(rows);
  }

  @override
  void initState() {
    super.initState();
    products = loadProducts();
    categories = loadCategories();
  }

  String categoryName(Map<String, dynamic> c) =>
    (c['name_ps'] ?? c['name_fa'] ?? c['name_en'] ?? 'کټګوري').toString();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('QAMVIO MARKET',
      style: TextStyle(fontWeight: FontWeight.w900))),
    body: RefreshIndicator(
      onRefresh: () async {
        setState(() { products = loadProducts(); categories = loadCategories(); });
        await products;
      },
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF176B52), borderRadius: BorderRadius.circular(20)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ښه راغلاست!', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold)),
            Text('د خپلې خوښې محصولات په اسانۍ ومومئ.', style: TextStyle(color: Colors.white)),
          ]),
        ),
        const SizedBox(height: 16),
        TextField(onChanged: (v) => setState(() => search = v.toLowerCase().trim()),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'محصول ولټوئ...')),
        const SizedBox(height: 20),
        Text('کټګورۍ', style: Theme.of(context).textTheme.titleLarge),
        SizedBox(height: 54, child: FutureBuilder(
          future: categories,
          builder: (context, snap) {
            if (snap.hasError) return const Center(child: Text('کټګورۍ نه لوډېږي'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (snap.data!.isEmpty) return const Center(child: Text('کټګورۍ لا نه دي اضافه شوي'));
            return ListView(scrollDirection: Axis.horizontal,
              children: snap.data!.map((c) => Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Chip(label: Text(categoryName(c))),
              )).toList());
          },
        )),
        const SizedBox(height: 16),
        Text('نوي محصولات', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
        FutureBuilder(
          future: products,
          builder: (context, snap) {
            if (snap.hasError) return Text('د محصولاتو لوستل ناکام شول: ${snap.error}');
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!.where((p) =>
              p['name'].toString().toLowerCase().contains(search)).toList();
            if (list.isEmpty) return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('محصولات لا نه دي اضافه شوي.', textAlign: TextAlign.center));
            return GridView.builder(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              itemCount: list.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, childAspectRatio: .72, crossAxisSpacing: 12, mainAxisSpacing: 12),
              itemBuilder: (context, i) => ProductCard(product: list[i]));
          },
        ),
      ]),
    ),
  );
}

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product});
  final Map<String, dynamic> product;

  @override
  Widget build(BuildContext context) {
    final imgs = product['product_images'];
    final image = imgs is List && imgs.isNotEmpty ? imgs.first['url']?.toString() : null;
    final stock = (product['stock_qty'] as num?)?.toInt() ?? 0;
    return Card(
      clipBehavior: Clip.antiAlias, color: Colors.white, elevation: 0,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: image == null
          ? const Icon(Icons.shopping_bag_outlined, size: 48)
          : Image.network(image, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported))),
        Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
          child: Text(product['name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text('${product['price']} AFN',
            style: const TextStyle(color: Color(0xFF176B52), fontWeight: FontWeight.bold))),
        Align(alignment: AlignmentDirectional.centerEnd,
          child: IconButton(
            onPressed: stock <= 0 ? null : () {
              final ok = context.read<CartStore>().add(product);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(ok ? 'ټوکرۍ ته اضافه شو' : 'په یوه Order کې د یوه دوکان محصولات اخیستل کېږي')));
            },
            icon: const Icon(Icons.add_shopping_cart))),
      ]),
    );
  }
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('کټګورۍ')),
    body: FutureBuilder(
      future: supabase.from('categories').select('id,name_en,name_ps,name_fa,is_active')
        .eq('is_active', true).order('name_en'),
      builder: (context, snap) {
        if (snap.hasError) return const Center(child: Text('کټګورۍ نه لوډېږي'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = List<Map<String, dynamic>>.from(snap.data!);
        if (rows.isEmpty) return const Center(child: Text('کټګورۍ لا نشته'));
        return ListView(children: rows.map((c) => ListTile(
          leading: const Icon(Icons.category_outlined),
          title: Text((c['name_ps'] ?? c['name_fa'] ?? c['name_en']).toString()),
        )).toList());
      },
    ),
  );
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('د پېرود ټوکرۍ')),
    body: Consumer<CartStore>(builder: (context, cart, _) {
      if (cart.items.isEmpty) return const Center(child: Text('ټوکرۍ تشه ده'));
      return Column(children: [
        Expanded(child: ListView(children: cart.items.map((p) => ListTile(
          title: Text(p['name'].toString()),
          subtitle: Text('${p['price']} AFN × ${p['qty']}'),
          trailing: Wrap(children: [
            IconButton(onPressed: () => cart.changeQty(p['id'].toString(), -1), icon: const Icon(Icons.remove)),
            Text('${p['qty']}'),
            IconButton(onPressed: () => cart.changeQty(p['id'].toString(), 1), icon: const Icon(Icons.add)),
          ]),
        )).toList())),
        SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
          Text('ټولټال: ${cart.total} AFN', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('Checkout او د پتې ثبتول په راتلونکي پړاو کې وصلېږي.'),
        ]))),
      ]);
    }),
  );
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final user = supabase.auth.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('زما حساب')),
      body: FutureBuilder(
        future: user == null ? null : supabase.from('users')
          .select('id,full_name,phone,language,is_active').eq('id', user.id).maybeSingle(),
        builder: (context, snap) {
          final profile = snap.data;
          return ListView(padding: const EdgeInsets.all(20), children: [
            const CircleAvatar(radius: 38, child: Icon(Icons.person, size: 38)),
            const SizedBox(height: 12),
            Center(child: Text(profile?['full_name']?.toString() ?? 'QAMVIO کارن')),
            Center(child: Text(profile?['phone']?.toString() ?? user?.phone ?? '')),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => supabase.auth.signOut(),
              icon: const Icon(Icons.logout), label: const Text('له حسابه وتلئ')),
          ]);
        },
      ),
    );
  }
}
