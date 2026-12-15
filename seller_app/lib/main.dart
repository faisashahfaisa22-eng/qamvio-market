import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_config.dart';
import 'core/password_policy.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    anonKey: AppConfig.supabasePublishableKey,
  );
  runApp(const QamvioSellerApp());
}

final supabase = Supabase.instance.client;
const brandGreen = Color(0xFF087A50);
const pageBackground = Color(0xFFF5F8F6);

class QamvioSellerApp extends StatelessWidget {
  const QamvioSellerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QAMVIO SELLER',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brandGreen),
        scaffoldBackgroundColor: pageBackground,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE2EAE5)),
          ),
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        if (snapshot.data?.event == AuthChangeEvent.passwordRecovery) {
          return const SellerPasswordRecoveryScreen();
        }
        return supabase.auth.currentSession == null
            ? const SellerAuthScreen()
            : const SellerAccessGate();
      },
    );
  }
}

class SellerAuthScreen extends StatefulWidget {
  const SellerAuthScreen({super.key});

  @override
  State<SellerAuthScreen> createState() => _SellerAuthScreenState();
}

class _SellerAuthScreenState extends State<SellerAuthScreen> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  bool registering = false;
  bool waitingForEmail = false;
  bool busy = false;
  bool hidePassword = true;
  String? message;
  String? error;

  bool isStrongPassword(String value) => PasswordPolicy.isStrong(value);

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      message = null;
    });

    try {
      final address = email.text.trim().toLowerCase();
      if (registering) {
        final result = await supabase.auth.signUp(
          email: address,
          password: password.text,
          emailRedirectTo: AppConfig.authRedirectUrl,
          data: {
            'full_name': name.text.trim(),
            'language': 'ps',
          },
        );
        if (result.session == null) {
          setState(() {
            waitingForEmail = true;
            message =
                'د تایید لینک ستا ایمیل ته ولېږل شو. Inbox او Spam وګوره، لینک خلاص کړه، بیا دلته Login وکړه.';
          });
        } else {
          setState(() => message = 'حساب جوړ شو. د دوکان معلومات ثبت کړه.');
        }
      } else {
        await supabase.auth.signInWithPassword(
          email: address,
          password: password.text,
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

  Future<void> sendPasswordReset() async {
    final address = email.text.trim().toLowerCase();
    if (address.isEmpty ||
        !RegExp(r'^[^@]+@[^@]+\\.[^@]+
    final address = email.text.trim().toLowerCase();
    if (address.isEmpty) {
      setState(() => error = 'لومړی خپل ایمیل ولیکه.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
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
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.storefront_rounded,
                        size: 76, color: brandGreen),
                    const SizedBox(height: 14),
                    const Text(
                      'QAMVIO SELLER',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'د خپل دوکان مدیریت په یوه ځای کې',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      waitingForEmail
                          ? 'ایمیل تایید کړه'
                          : (registering ? 'د Seller حساب جوړ کړه' : 'Seller Login'),
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    if (registering && !waitingForEmail) ...[
                      TextFormField(
                        controller: name,
                        decoration:
                            const InputDecoration(labelText: 'بشپړ نوم'),
                        validator: (v) => (v == null || v.trim().length < 2)
                            ? 'خپل بشپړ نوم ولیکه.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (v) => (v == null ||
                              !RegExp(r'^[^@]+@[^@]+\.[^@]+$')
                                  .hasMatch(v.trim()))
                          ? 'صحیح ایمیل ولیکه.'
                          : null,
                    ),
                    if (!waitingForEmail) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: password,
                        obscureText: hidePassword,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                                () => hidePassword = !hidePassword),
                            icon: Icon(hidePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) {
                            return 'پاسورډ ولیکه.';
                          }
                          if (registering && !isStrongPassword(v)) {
                            return '۸+ توري، غټ/کوچنی حرف، شمېره او نښه وکاروه.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Text(busy
                            ? 'لږ صبر وکړه...'
                            : (registering ? 'حساب جوړ کړه' : 'Login')),
                      ),
                      if (!registering)
                        TextButton(
                          onPressed: busy ? null : sendPasswordReset,
                          child: const Text('پاسورډ دې هېر شوی؟'),
                        ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                  registering = !registering;
                                  error = null;
                                  message = null;
                                }),
                        child: Text(registering
                            ? 'حساب لرې؟ Login وکړه'
                            : 'نوی Seller یې؟ حساب جوړ کړه'),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      FilledButton.tonal(
                        onPressed: busy ? null : resendVerification,
                        child: Text(busy
                            ? 'لږ صبر وکړه...'
                            : 'د تایید لینک بیا ولېږه'),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          waitingForEmail = false;
                          registering = false;
                          message = null;
                          error = null;
                        }),
                        child: const Text('بېرته Login ته لاړ شه'),
                      ),
                    ],
                    if (message != null) ...[
                      const SizedBox(height: 12),
                      Text(message!,
                          style: const TextStyle(color: brandGreen)),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 18),
                    const Text(
                      'د Seller حساب فعالولو لپاره ایمیل باید تایید شي. د دوکان جوړولو غوښتنه به د QAMVIO له خوا وکتل شي.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SellerPasswordRecoveryScreen extends StatefulWidget {
  const SellerPasswordRecoveryScreen({super.key});

  @override
  State<SellerPasswordRecoveryScreen> createState() =>
      _SellerPasswordRecoveryScreenState();
}

class _SellerPasswordRecoveryScreenState
    extends State<SellerPasswordRecoveryScreen> {
  final formKey = GlobalKey<FormState>();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();
  bool busy = false;
  bool hidePassword = true;
  String? error;

  Future<void> savePassword() async {
    if (!formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await supabase.auth.updateUser(
        UserAttributes(password: password.text),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('پاسورډ بدل شو. اوس په نوي پاسورډ Login وکړه.'),
        ),
      );
      await supabase.auth.signOut();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'پاسورډ بدل نه شو. لینک بیا وغواړه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    password.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('نوی پاسورډ جوړ کړه')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.lock_reset, size: 64, color: brandGreen),
                    const SizedBox(height: 16),
                    const Text(
                      'خپل نوی قوي پاسورډ ولیکه.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: password,
                      obscureText: hidePassword,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'نوی پاسورډ',
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => hidePassword = !hidePassword),
                          icon: Icon(hidePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || !PasswordPolicy.isStrong(value)) {
                          return '۸+ توري، غټ/کوچنی حرف، شمېره او نښه وکاروه.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: confirmPassword,
                      obscureText: hidePassword,
                      textDirection: TextDirection.ltr,
                      decoration:
                          const InputDecoration(labelText: 'پاسورډ بیا ولیکه'),
                      validator: (value) => value != password.text
                          ? 'دواړه پاسورډونه یو شان نه دي.'
                          : null,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: busy ? null : savePassword,
                      child: Text(busy ? 'لږ صبر وکړه...' : 'پاسورډ بدل کړه'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SellerAccessGate extends StatefulWidget {
  const SellerAccessGate({super.key});

  @override
  State<SellerAccessGate> createState() => _SellerAccessGateState();
}

class _SellerAccessGateState extends State<SellerAccessGate> {
  late Future<List<Map<String, dynamic>>> shopsFuture;

  @override
  void initState() {
    super.initState();
    shopsFuture = loadSellerShops();
  }

  Future<List<Map<String, dynamic>>> loadSellerShops() async {
    // Existing backend grants seller access only to verified active accounts.
    await supabase.rpc('qm_request_seller_role');
    final result = await supabase.rpc('qm_my_shops');
    return List<Map<String, dynamic>>.from(result as List);
  }

  void reload() {
    setState(() => shopsFuture = loadSellerShops());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: shopsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LoadingScreen(message: 'ستا Seller حساب چمتو کېږي...');
        }
        if (snapshot.hasError) {
          return ErrorScreen(
            message: snapshot.error.toString(),
            onRetry: reload,
          );
        }
        final shops = snapshot.data ?? [];
        if (shops.isEmpty) {
          return ShopApplicationScreen(onSubmitted: reload);
        }
        final shop = shops.first;
        final status = shop['status']?.toString() ?? 'pending';
        if (status == 'pending') {
          return PendingShopScreen(shop: shop, onRefresh: reload);
        }
        if (status == 'suspended') {
          return SuspendedShopScreen(shop: shop, onRefresh: reload);
        }
        return SellerShell(shop: shop);
      },
    );
  }
}

class ShopApplicationScreen extends StatefulWidget {
  const ShopApplicationScreen({super.key, required this.onSubmitted});
  final VoidCallback onSubmitted;

  @override
  State<ShopApplicationScreen> createState() => _ShopApplicationScreenState();
}

class _ShopApplicationScreenState extends State<ShopApplicationScreen> {
  final formKey = GlobalKey<FormState>();
  final shopName = TextEditingController();
  final description = TextEditingController();
  final district = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Login required');
      await supabase.from('shops').insert({
        'owner_id': user.id,
        'name': shopName.text.trim(),
        'description': description.text.trim(),
        'district': district.text.trim(),
      });
      widget.onSubmitted();
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    shopName.dispose();
    description.dispose();
    district.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('د خپل دوکان ثبتول')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.add_business_rounded,
              size: 64, color: brandGreen),
          const SizedBox(height: 12),
          const Text(
            'QAMVIO ته ښه راغلاست، Seller!',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'د دوکان معلومات ولیکه. ستا غوښتنه به د تایید لپاره Admin ته ولېږل شي.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 24),
          Form(
            key: formKey,
            child: Column(
              children: [
                TextFormField(
                  controller: shopName,
                  decoration: const InputDecoration(labelText: 'د دوکان نوم'),
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'د دوکان نوم ولیکه.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: district,
                  decoration: const InputDecoration(
                      labelText: 'ولسوالۍ / District'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'ولسوالي ولیکه.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: description,
                  minLines: 3,
                  maxLines: 5,
                  decoration:
                      const InputDecoration(labelText: 'د دوکان پېژندنه'),
                ),
                const SizedBox(height: 18),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                        busy ? 'غوښتنه لېږل کېږي...' : 'د دوکان غوښتنه ولېږه'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PendingShopScreen extends StatelessWidget {
  const PendingShopScreen(
      {super.key, required this.shop, required this.onRefresh});
  final Map<String, dynamic> shop;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.hourglass_top_rounded,
                  color: Colors.orange, size: 72),
              const SizedBox(height: 16),
              const Text('د دوکان غوښتنه د تایید په انتظار کې ده',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(shop['name']?.toString() ?? '',
                  style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 20),
              FilledButton.tonal(
                onPressed: onRefresh,
                child: const Text('بیا وګوره'),
              ),
              TextButton(
                onPressed: () => supabase.auth.signOut(),
                child: const Text('له حسابه ووځه'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SuspendedShopScreen extends StatelessWidget {
  const SuspendedShopScreen(
      {super.key, required this.shop, required this.onRefresh});
  final Map<String, dynamic> shop;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.store_mall_directory_outlined,
                  color: Colors.red, size: 70),
              const SizedBox(height: 16),
              const Text('دا دوکان اوس مهال ځنډول شوی دی.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(shop['name']?.toString() ?? ''),
              const SizedBox(height: 18),
              OutlinedButton(
                  onPressed: onRefresh, child: const Text('بیا وګوره')),
              TextButton(
                onPressed: () => supabase.auth.signOut(),
                child: const Text('Logout'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SellerShell extends StatefulWidget {
  const SellerShell({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerShell> createState() => _SellerShellState();
}

class _SellerShellState extends State<SellerShell> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      SellerOverviewScreen(shop: widget.shop),
      SellerOrdersScreen(shop: widget.shop),
      SellerProductsScreen(shop: widget.shop),
      SellerWalletScreen(shop: widget.shop),
      SellerNotificationsScreen(),
      SellerProfileScreen(shop: widget.shop),
    ];
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) => setState(() => index = value),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined), label: 'ډشبورډ'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'فرمایشونه'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), label: 'محصولات'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined), label: 'والټ'),
          NavigationDestination(
              icon: Icon(Icons.notifications_none), label: 'خبرتیاوې'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'حساب'),
        ],
      ),
    );
  }
}

class SellerOverviewScreen extends StatefulWidget {
  const SellerOverviewScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerOverviewScreen> createState() => _SellerOverviewScreenState();
}

class _SellerOverviewScreenState extends State<SellerOverviewScreen> {
  late Future<Map<String, int>> summary;

  @override
  void initState() {
    super.initState();
    summary = loadSummary();
  }

  Future<Map<String, int>> loadSummary() async {
    final shopId = widget.shop['id'].toString();
    final productRows = await supabase
        .from('products')
        .select('id,deleted_at')
        .eq('shop_id', shopId);
    final orderRows = await supabase
        .from('orders')
        .select('id,status,total')
        .eq('shop_id', shopId);
    final products = List<Map<String, dynamic>>.from(productRows)
        .where((p) => p['deleted_at'] == null)
        .length;
    final orders = List<Map<String, dynamic>>.from(orderRows);
    final openOrders = orders
        .where((o) => !['delivered', 'cancelled', 'refunded']
            .contains(o['status']))
        .length;
    final sales = orders
        .where((o) => o['status'] == 'delivered')
        .fold<int>(0, (sum, o) => sum + ((o['total'] as num?)?.toInt() ?? 0));
    return {
      'products': products,
      'orders': orders.length,
      'open': openOrders,
      'sales': sales,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('QAMVIO SELLER',
            style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => summary = loadSummary()),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: brandGreen,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ښه راغلاست!',
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 4),
                  Text(
                    widget.shop['name']?.toString() ?? 'زما دوکان',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text('خپل محصولات او فرمایشونه دلته اداره کړه.',
                      style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            FutureBuilder<Map<String, int>>(
              future: summary,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text('ډشبورډ لوډ نه شو: ${snapshot.error}');
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data!;
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                            child: StatCard(
                                title: 'محصولات',
                                value: '${data['products']}',
                                icon: Icons.inventory_2_outlined)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: StatCard(
                                title: 'ټول فرمایشونه',
                                value: '${data['orders']}',
                                icon: Icons.receipt_long_outlined)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                            child: StatCard(
                                title: 'فعال فرمایشونه',
                                value: '${data['open']}',
                                icon: Icons.pending_actions_outlined)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: StatCard(
                                title: 'تحویل شوي پلور',
                                value: '${data['sales']} AFN',
                                icon: Icons.payments_outlined)),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            const Text('یادونه',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            const SizedBox(height: 8),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline, color: brandGreen),
                title: Text('د فرمایش Status یوازې په ټاکلي ترتیب بدل کړه.'),
                subtitle: Text(
                    'Placed → Accepted → Preparing → Ready. وروسته Delivery د Rider له خوا کېږي.'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard(
      {super.key,
      required this.title,
      required this.value,
      required this.icon});
  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: brandGreen, size: 25),
            const SizedBox(height: 12),
            Text(value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(title,
                style: const TextStyle(color: Colors.black54, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class SellerOrdersScreen extends StatefulWidget {
  const SellerOrdersScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerOrdersScreen> createState() => _SellerOrdersScreenState();
}

class _SellerOrdersScreenState extends State<SellerOrdersScreen> {
  late Future<List<Map<String, dynamic>>> orders;
  String statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    orders = loadOrders();
  }

  Future<List<Map<String, dynamic>>> loadOrders() async {
    final rows = await supabase
        .from('orders')
        .select(
            'id,order_no,buyer_name,status,total,subtotal,delivery_fee,placed_at,delivery_address_label,delivery_province,delivery_district,delivery_street,payment_method,payment_status,note,order_items(product_name,qty,unit_price,line_total)')
        .eq('shop_id', widget.shop['id'].toString())
        .order('placed_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> advanceOrder(Map<String, dynamic> order) async {
    final current = order['status']?.toString() ?? '';
    final next = switch (current) {
      'placed' => 'accepted',
      'accepted' => 'preparing',
      'preparing' => 'ready',
      _ => '',
    };
    if (next.isEmpty) return;
    try {
      await supabase.rpc('qm_seller_update_order_status', params: {
        'p_order_id': order['id'].toString(),
        'p_new_status': next,
        'p_note': 'Updated from QAMVIO SELLER',
      });
      if (mounted) {
        setState(() => orders = loadOrders());
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('د فرمایش حالت بدل شو.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('بدلون ناکام شو: $e')));
      }
    }
  }

  String statusText(String status) => switch (status) {
        'placed' => 'نوی فرمایش',
        'accepted' => 'منل شوی',
        'preparing' => 'چمتو کېږي',
        'ready' => 'د لېږلو لپاره تیار',
        'out_for_delivery' => 'په لاره کې',
        'delivered' => 'تحویل شوی',
        'cancelled' => 'لغوه شوی',
        'refunded' => 'بېرته ورکړل شوی',
        _ => status,
      };

  String nextText(String status) => switch (status) {
        'placed' => 'فرمایش ومنه',
        'accepted' => 'چمتو کول پیل کړه',
        'preparing' => 'Ready وټاکه',
        _ => '',
      };

  Widget orderFilterChip(String value, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: statusFilter == value,
        onSelected: (_) => setState(() => statusFilter = value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('د مشتریانو فرمایشونه')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: orders,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('فرمایشونه لوډ نه شول: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('تر اوسه فرمایش نشته.'));
          }
          final visibleRows = statusFilter == 'all'
              ? rows
              : rows.where((order) => order['status'] == statusFilter).toList();
          return RefreshIndicator(
            onRefresh: () async => setState(() => orders = loadOrders()),
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visibleRows.length + 1 + (visibleRows.isEmpty ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          orderFilterChip('all', 'ټول'),
                          orderFilterChip('placed', 'نوي'),
                          orderFilterChip('accepted', 'منل شوي'),
                          orderFilterChip('preparing', 'چمتو کېږي'),
                          orderFilterChip('ready', 'تیار'),
                          orderFilterChip('out_for_delivery', 'په لاره'),
                          orderFilterChip('delivered', 'تحویل شوي'),
                          orderFilterChip('cancelled', 'لغوه شوي'),
                        ],
                      ),
                    ),
                  );
                }
                if (visibleRows.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: Text('په دې حالت کې فرمایش نشته.')),
                  );
                }
                final order = visibleRows[index - 1];
                final status = order['status'].toString();
                final items = List<Map<String, dynamic>>.from(
                    (order['order_items'] as List?) ?? []);
                final next = nextText(status);
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ExpansionTile(
                    title: Text('Order ${order['order_no']}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${statusText(status)} • ${order['total']} AFN'),
                    childrenPadding:
                        const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      ...items.map((item) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(item['product_name'].toString()),
                            subtitle: Text(
                                '${item['qty']} × ${item['unit_price']} AFN'),
                            trailing: Text('${item['line_total']} AFN'),
                          )),
                      const Divider(),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'د پېرودونکي نوم: ${(order['buyer_name'] ?? 'مشتری').toString()}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'د سپارلو پته: ${order['delivery_address_label'] ?? 'پته'}',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '${order['delivery_province'] ?? ''}، ${order['delivery_district'] ?? ''}، ${order['delivery_street'] ?? ''}',
                              textAlign: TextAlign.right,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('د توکو بیه: ${order['subtotal']} AFN'),
                            Text('Delivery: ${order['delivery_fee']} AFN'),
                            Text(
                              'د پیسو طریقه: ${order['payment_method'] == 'cod' ? 'د سپارلو پر مهال نغدې' : order['payment_method']}',
                            ),
                            Text('د تادیې حالت: ${order['payment_status']}'),
                            Text(
                              'ټولټال: ${order['total']} AFN',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            if ((order['note'] ?? '').toString().isNotEmpty)
                              Text('د مشتری یادښت: ${order['note']}'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (next.isNotEmpty)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () => advanceOrder(order),
                            child: Text(next),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class SellerProductsScreen extends StatefulWidget {
  const SellerProductsScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerProductsScreen> createState() => _SellerProductsScreenState();
}

class _SellerProductsScreenState extends State<SellerProductsScreen> {
  late Future<List<Map<String, dynamic>>> products;

  @override
  void initState() {
    super.initState();
    products = loadProducts();
  }

  Future<List<Map<String, dynamic>>> loadProducts() async {
    final rows = await supabase
        .from('products')
        .select(
            'id,name,description,unit,price,stock_qty,weight_kg,is_listed,deleted_at,product_images(url)')
        .eq('shop_id', widget.shop['id'].toString())
        .order('updated_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows)
        .where((p) => p['deleted_at'] == null)
        .toList();
  }

  void refreshProducts() {
    setState(() => products = loadProducts());
  }

  Future<void> addProduct() async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AddProductDialog(shopId: widget.shop['id'].toString()),
    );
    if (saved == true && mounted) refreshProducts();
  }

  Future<void> editProduct(Map<String, dynamic> product) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditProductDialog(
        shopId: widget.shop['id'].toString(),
        product: product,
      ),
    );
    if (saved == true && mounted) refreshProducts();
  }

  Future<void> deleteProduct(Map<String, dynamic> product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('محصول حذفول؟'),
        content: Text('آیا غواړې «${product['name']}» له پلور څخه لرې کړې؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('نه'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('هو، حذف یې کړه'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await supabase.rpc('qm_seller_soft_delete_product', params: {
        'p_product_id': product['id'].toString(),
      });
      if (mounted) {
        refreshProducts();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('محصول له لېست څخه لرې شو.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('محصول حذف نه شو: $e')),
        );
      }
    }
  }

  Future<void> addStock(Map<String, dynamic> product) async {
    final controller = TextEditingController();
    final amount = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Stock زیات کړه: ${product['name']}'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'مقدار'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('لغوه'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
                dialogContext, double.tryParse(controller.text.trim())),
            child: const Text('ثبت کړه'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (amount == null || amount <= 0) return;
    try {
      await supabase.rpc('qm_seller_adjust_stock', params: {
        'p_product_id': product['id'].toString(),
        'p_delta': amount,
        'p_note': 'Stock added from QAMVIO SELLER',
      });
      if (mounted) {
        refreshProducts();
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Stock تازه شو.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Stock بدل نه شو: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('زما محصولات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addProduct,
        backgroundColor: brandGreen,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('نوی محصول'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: products,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('محصولات لوډ نه شول: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('تر اوسه محصول نه دی ثبت شوی.'));
          }
          return RefreshIndicator(
            onRefresh: () async => refreshProducts(),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final product = rows[index];
                final images = (product['product_images'] as List?) ?? [];
                final image = images.isNotEmpty ? images.first['url'] : null;
                final listed = product['is_listed'] == true;
                return Card(
                  child: ListTile(
                    leading: image == null
                        ? const CircleAvatar(
                            child: Icon(Icons.inventory_2_outlined))
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(image.toString(),
                                width: 54,
                                height: 54,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.image_not_supported))),
                    title: Text(product['name'].toString()),
                    subtitle: Text(
                        '${product['price']} AFN • Stock: ${product['stock_qty']} • ${product['unit']} • ${listed ? 'په بازار کې' : 'پټ شوی'}'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') editProduct(product);
                        if (action == 'stock') addStock(product);
                        if (action == 'delete') deleteProduct(product);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: 'edit',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.edit_outlined),
                              title: Text('Edit محصول'),
                            )),
                        PopupMenuItem(
                            value: 'stock',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.add_box_outlined),
                              title: Text('Stock زیات کړه'),
                            )),
                        PopupMenuItem(
                            value: 'delete',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.delete_outline, color: Colors.red),
                              title: Text('حذفول'),
                            )),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class EditProductDialog extends StatefulWidget {
  const EditProductDialog({
    super.key,
    required this.shopId,
    required this.product,
  });
  final String shopId;
  final Map<String, dynamic> product;

  @override
  State<EditProductDialog> createState() => _EditProductDialogState();
}

class _EditProductDialogState extends State<EditProductDialog> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController name;
  late final TextEditingController description;
  late final TextEditingController price;
  late final TextEditingController weight;
  late String unit;
  late bool isListed;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.product['name']?.toString() ?? '');
    description = TextEditingController(
        text: widget.product['description']?.toString() ?? '');
    price = TextEditingController(
        text: widget.product['price']?.toString() ?? '');
    weight = TextEditingController(
        text: widget.product['weight_kg']?.toString() ?? '0');
    unit = widget.product['unit']?.toString() ?? 'piece';
    isListed = widget.product['is_listed'] == true;
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await supabase.from('products').update({
        'name': name.text.trim(),
        'description': description.text.trim(),
        'price': int.parse(price.text.trim()),
        'unit': unit,
        'weight_kg': double.parse(weight.text.trim()),
        'is_listed': isListed,
      }).eq('id', widget.product['id'].toString())
        .eq('shop_id', widget.shopId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    price.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('محصول Edit کړه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'د محصول نوم'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'د محصول نوم ولیکه.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: description,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'تشریح'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'بیه (AFN)'),
                  validator: (v) {
                    final value = int.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سمه بیه ولیکه.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: unit,
                  decoration: const InputDecoration(labelText: 'واحد'),
                  items: const [
                    DropdownMenuItem(value: 'piece', child: Text('Piece')),
                    DropdownMenuItem(value: 'carton', child: Text('Carton')),
                    DropdownMenuItem(value: 'kg', child: Text('KG')),
                  ],
                  onChanged: (v) => setState(() => unit = v ?? 'piece'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: weight,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'وزن (KG)'),
                  validator: (v) {
                    final value = double.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سم وزن ولیکه.'
                        : null;
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: isListed,
                  onChanged: (v) => setState(() => isListed = v),
                  title: const Text('په QAMVIO MARKET کې ښکاره کول'),
                ),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('لغوه'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? 'ثبتېږي...' : 'بدلونونه Save کړه'),
        ),
      ],
    );
  }
}

class AddProductDialog extends StatefulWidget {
  const AddProductDialog({super.key, required this.shopId});
  final String shopId;

  @override
  State<AddProductDialog> createState() => _AddProductDialogState();
}

class _AddProductDialogState extends State<AddProductDialog> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final description = TextEditingController();
  final price = TextEditingController();
  final stock = TextEditingController(text: '0');
  final weight = TextEditingController(text: '0');
  String unit = 'piece';
  String? categoryId;
  XFile? image;
  bool busy = false;
  String? error;
  List<Map<String, dynamic>> categories = [];

  @override
  void initState() {
    super.initState();
    loadCategories();
  }

  Future<void> loadCategories() async {
    try {
      final rows = await supabase
          .from('categories')
          .select('id,name_ps,name_fa,name_ur,name_en')
          .eq('is_active', true)
          .order('name_en');
      if (mounted) {
        setState(() => categories = List<Map<String, dynamic>>.from(rows));
      }
    } catch (_) {
      // Category is optional in the existing products schema.
    }
  }

  Future<void> chooseImage() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1600,
    );
    if (picked != null && mounted) setState(() => image = picked);
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final inserted = await supabase
          .from('products')
          .insert({
            'shop_id': widget.shopId,
            'category_id': categoryId,
            'name': name.text.trim(),
            'description': description.text.trim(),
            'unit': unit,
            'price': int.parse(price.text.trim()),
            'stock_qty': 0,
            'weight_kg': double.tryParse(weight.text.trim()) ?? 0,
            'is_listed': true,
          })
          .select('id')
          .single();
      final productId = inserted['id'].toString();

      final initialStock = double.tryParse(stock.text.trim()) ?? 0;
      if (initialStock > 0) {
        await supabase.rpc('qm_seller_adjust_stock', params: {
          'p_product_id': productId,
          'p_delta': initialStock,
          'p_note': 'Initial stock from QAMVIO SELLER',
        });
      }

      if (image != null) {
        try {
          final isPng = image!.name.toLowerCase().endsWith('.png');
          final extension = isPng ? 'png' : 'jpg';
          final contentType = isPng ? 'image/png' : 'image/jpeg';
          final path =
              '${widget.shopId}/$productId/${DateTime.now().microsecondsSinceEpoch}.$extension';
          await supabase.storage.from('product-media').uploadBinary(
                path,
                await image!.readAsBytes(),
                fileOptions: FileOptions(
                  contentType: contentType,
                  upsert: false,
                ),
              );
          final publicUrl =
              supabase.storage.from('product-media').getPublicUrl(path);
          await supabase.from('product_images').insert({
            'product_id': productId,
            'url': publicUrl,
            'sort_order': 0,
          });
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('محصول ثبت شو، خو انځور اپلوډ نه شو.')));
          }
        }
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    price.dispose();
    stock.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('نوی محصول ثبت کړه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'د محصول نوم'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'د محصول نوم ولیکه.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: description,
                  minLines: 2,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(labelText: 'تشریح (اختیاري)'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'بیه (AFN)'),
                  validator: (v) {
                    final value = int.tryParse((v ?? '').trim());
                    return value == null || value <= 0
                        ? 'سمه بیه ولیکه.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: unit,
                  decoration: const InputDecoration(labelText: 'واحد'),
                  items: const [
                    DropdownMenuItem(value: 'piece', child: Text('Piece')),
                    DropdownMenuItem(value: 'carton', child: Text('Carton')),
                    DropdownMenuItem(value: 'kg', child: Text('KG')),
                  ],
                  onChanged: (v) => setState(() => unit = v ?? 'piece'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: stock,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'لومړنی Stock'),
                  validator: (v) {
                    final value = double.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سم مقدار ولیکه.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: weight,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'وزن (KG، اختیاري)'),
                  validator: (v) {
                    final value = double.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سم وزن ولیکه.'
                        : null;
                  },
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    value: categoryId,
                    decoration:
                        const InputDecoration(labelText: 'کټګوري (اختیاري)'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('کټګوري نه ده ټاکل شوې')),
                      ...categories.map((c) => DropdownMenuItem<String?>(
                            value: c['id'].toString(),
                            child: Text((c['name_ps'] ??
                                    c['name_fa'] ??
                                    c['name_en'])
                                .toString()),
                          )),
                    ],
                    onChanged: (v) => setState(() => categoryId = v),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy ? null : chooseImage,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(image == null
                      ? 'د محصول انځور انتخاب کړه'
                      : 'انځور انتخاب شو'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('لغوه'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? 'ثبتېږي...' : 'محصول ثبت کړه'),
        ),
      ],
    );
  }
}

class SellerWalletScreen extends StatefulWidget {
  const SellerWalletScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerWalletScreen> createState() => _SellerWalletScreenState();
}

class _SellerWalletScreenState extends State<SellerWalletScreen> {
  late Future<WalletSnapshot> snapshot;

  @override
  void initState() {
    super.initState();
    snapshot = loadWallet();
  }

  Future<WalletSnapshot> loadWallet() async {
    final shopId = widget.shop['id'].toString();
    final balanceRow = await supabase
        .from('shop_wallet_balances')
        .select('balance')
        .eq('shop_id', shopId)
        .maybeSingle();
    final payoutRows = await supabase
        .from('payouts')
        .select('id,amount,method,status,requested_at,paid_at,note')
        .eq('shop_id', shopId)
        .order('requested_at', ascending: false)
        .limit(50);
    final transactionRows = await supabase
        .from('wallet_transactions')
        .select('id,type,amount,description,created_at')
        .eq('shop_id', shopId)
        .order('created_at', ascending: false)
        .limit(50);
    final payouts = List<Map<String, dynamic>>.from(payoutRows);
    final transactions = List<Map<String, dynamic>>.from(transactionRows);
    final balance = (balanceRow?['balance'] as num?)?.toInt() ?? 0;
    final reserved = payouts
        .where((p) => p['status'] == 'requested')
        .fold<int>(0, (sum, p) => sum + ((p['amount'] as num?)?.toInt() ?? 0));
    return WalletSnapshot(
      balance: balance,
      reserved: reserved,
      available: balance - reserved,
      payouts: payouts,
      transactions: transactions,
    );
  }

  void refreshWallet() {
    setState(() => snapshot = loadWallet());
  }

  Future<void> requestPayout(int available) async {
    final requested = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PayoutRequestDialog(
        shopId: widget.shop['id'].toString(),
        availableBalance: available,
      ),
    );
    if (requested == true && mounted) {
      refreshWallet();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('د پیسو ایستلو غوښتنه ثبت شوه.')),
      );
    }
  }

  String transactionLabel(String type) => switch (type) {
        'sale' => 'د فرمایش پلور',
        'commission' => 'د QAMVIO کمېشن',
        'payout' => 'د پیسو ایستل',
        'refund' => 'Refund',
        'delivery_fee' => 'Delivery Fee',
        'adjustment' => 'Balance Adjustment',
        _ => type,
      };

  String payoutStatus(String status) => switch (status) {
        'requested' => 'د تایید په انتظار',
        'paid' => 'ورکړل شوي',
        'rejected' => 'رد شوي',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Seller Wallet')),
      body: FutureBuilder<WalletSnapshot>(
        future: snapshot,
        builder: (context, state) {
          if (state.hasError) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text('Wallet لوډ نه شو: ${state.error}'),
            ));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = state.data!;
          return RefreshIndicator(
            onRefresh: () async => refreshWallet(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: brandGreen,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('د دوکان ټول Wallet Balance',
                          style: TextStyle(color: Colors.white70)),
                      const SizedBox(height: 8),
                      Text('${data.balance} AFN',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w900)),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _WalletAmount(
                              label: 'د ایستلو وړ',
                              amount: data.available,
                            ),
                          ),
                          Expanded(
                            child: _WalletAmount(
                              label: 'Reserved',
                              amount: data.reserved,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: data.available > 0
                        ? () => requestPayout(data.available)
                        : null,
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('د پیسو ایستلو غوښتنه'),
                  ),
                ),
                const SizedBox(height: 22),
                const Text('د Payout تاریخچه',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (data.payouts.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.history),
                      title: Text('تر اوسه د پیسو ایستلو غوښتنه نشته.'),
                    ),
                  )
                else
                  ...data.payouts.map((p) => Card(
                        child: ListTile(
                          leading: Icon(
                            p['status'] == 'paid'
                                ? Icons.check_circle_outline
                                : (p['status'] == 'rejected'
                                    ? Icons.cancel_outlined
                                    : Icons.hourglass_top),
                            color: p['status'] == 'paid'
                                ? brandGreen
                                : (p['status'] == 'rejected'
                                    ? Colors.red
                                    : Colors.orange),
                          ),
                          title: Text('${p['amount']} AFN • ${p['method']}'),
                          subtitle: Text(
                              '${payoutStatus(p['status'].toString())} • ${p['requested_at']}${p['note'] == null ? '' : '\n${p['note']}'}'),
                          isThreeLine: p['note'] != null,
                        ),
                      )),
                const SizedBox(height: 22),
                const Text('Wallet Transactions',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (data.transactions.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.receipt_long_outlined),
                      title: Text('تر اوسه مالي معامله نشته.'),
                    ),
                  )
                else
                  ...data.transactions.map((t) {
                    final amount = (t['amount'] as num?)?.toInt() ?? 0;
                    final positive = amount >= 0;
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          positive
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded,
                          color: positive ? brandGreen : Colors.red,
                        ),
                        title: Text(transactionLabel(t['type'].toString())),
                        subtitle: Text(
                            '${t['description'] ?? ''} • ${t['created_at']}'),
                        trailing: Text(
                          '${positive ? '+' : ''}${amount} AFN',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: positive ? brandGreen : Colors.red,
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }
}

class WalletSnapshot {
  const WalletSnapshot({
    required this.balance,
    required this.reserved,
    required this.available,
    required this.payouts,
    required this.transactions,
  });
  final int balance;
  final int reserved;
  final int available;
  final List<Map<String, dynamic>> payouts;
  final List<Map<String, dynamic>> transactions;
}

class _WalletAmount extends StatelessWidget {
  const _WalletAmount({required this.label, required this.amount});
  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 4),
        Text('${amount} AFN',
            style: const TextStyle(
                color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

class PayoutRequestDialog extends StatefulWidget {
  const PayoutRequestDialog({
    super.key,
    required this.shopId,
    required this.availableBalance,
  });
  final String shopId;
  final int availableBalance;

  @override
  State<PayoutRequestDialog> createState() => _PayoutRequestDialogState();
}

class _PayoutRequestDialogState extends State<PayoutRequestDialog> {
  final formKey = GlobalKey<FormState>();
  final amount = TextEditingController();
  final details = TextEditingController();
  String method = 'Hawala';
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await supabase.rpc('qm_seller_request_payout', params: {
        'p_shop_id': widget.shopId,
        'p_amount': int.parse(amount.text.trim()),
        'p_method': method,
        'p_note': details.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    amount.dispose();
    details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('د پیسو ایستلو غوښتنه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('Available: ${widget.availableBalance} AFN'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'مقدار (AFN)'),
                  validator: (v) {
                    final value = int.tryParse((v ?? '').trim());
                    if (value == null || value <= 0) return 'سم مقدار ولیکه.';
                    if (value > widget.availableBalance) {
                      return 'مقدار له موجود Balance څخه زیات دی.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: method,
                  decoration:
                      const InputDecoration(labelText: 'د پیسو ترلاسه کولو طریقه'),
                  items: const [
                    DropdownMenuItem(value: 'Hawala', child: Text('Hawala')),
                    DropdownMenuItem(
                        value: 'Bank transfer', child: Text('Bank transfer')),
                    DropdownMenuItem(
                        value: 'Mobile wallet', child: Text('Mobile wallet')),
                    DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (v) => setState(() => method = v ?? 'Hawala'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: details,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'د حساب / ترلاسه کوونکي معلومات',
                    hintText: 'شمېره، نوم یا نور اړین معلومات',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'د پیسو ترلاسه کولو معلومات ولیکه.'
                      : null,
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('لغوه'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'لېږل کېږي...' : 'غوښتنه ولېږه'),
        ),
      ],
    );
  }
}

class SellerNotificationsScreen extends StatefulWidget {
  const SellerNotificationsScreen({super.key});

  @override
  State<SellerNotificationsScreen> createState() =>
      _SellerNotificationsScreenState();
}

class _SellerNotificationsScreenState extends State<SellerNotificationsScreen> {
  late Future<List<Map<String, dynamic>>> notifications;

  @override
  void initState() {
    super.initState();
    notifications = loadNotifications();
  }

  Future<List<Map<String, dynamic>>> loadNotifications() async {
    final userId = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('notifications')
        .select('id,title,body,is_read,created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  void refreshNotifications() {
    setState(() => notifications = loadNotifications());
  }

  Future<void> markRead(Map<String, dynamic> notification) async {
    if (notification['is_read'] == true) return;
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('id', notification['id'].toString())
          .eq('user_id', supabase.auth.currentUser!.id);
      if (mounted) refreshNotifications();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خبرتیا لوستل شوې نه شوه: $e')),
        );
      }
    }
  }

  Future<void> markAllRead() async {
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('user_id', supabase.auth.currentUser!.id)
          .eq('is_read', false);
      if (mounted) refreshNotifications();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خبرتیاوې تازه نه شوې: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('خبرتیاوې'),
        actions: [
          TextButton(
            onPressed: markAllRead,
            child: const Text('ټولې لوستل شوې وټاکه'),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: notifications,
        builder: (context, state) {
          if (state.hasError) {
            return Center(child: Text('خبرتیاوې لوډ نه شوې: ${state.error}'));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = state.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('اوس مهال نوې خبرتیا نشته.'));
          }
          return RefreshIndicator(
            onRefresh: () async => refreshNotifications(),
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final item = rows[index];
                final read = item['is_read'] == true;
                return Card(
                  color: read ? Colors.white : const Color(0xFFEAF5EF),
                  child: ListTile(
                    onTap: () => markRead(item),
                    leading: Icon(
                      read
                          ? Icons.notifications_none
                          : Icons.notifications_active,
                      color: brandGreen,
                    ),
                    title: Text(
                      item['title'].toString(),
                      style: TextStyle(
                          fontWeight:
                              read ? FontWeight.normal : FontWeight.bold),
                    ),
                    subtitle: Text(
                        '${item['body']}\n${item['created_at']}'),
                    isThreeLine: true,
                    trailing: read
                        ? null
                        : const Icon(Icons.circle,
                            color: brandGreen, size: 9),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class SellerProfileScreen extends StatelessWidget {
  const SellerProfileScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  Widget build(BuildContext context) {
    final user = supabase.auth.currentUser;
    final commission = (shop['commission_pct'] as num?)?.toString() ?? '0';
    return Scaffold(
      appBar: AppBar(title: const Text('Seller حساب')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const CircleAvatar(
            radius: 42,
            backgroundColor: Color(0xFFE0F0E8),
            child: Icon(Icons.storefront, color: brandGreen, size: 42),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(shop['name']?.toString() ?? 'زما دوکان',
                style:
                    const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 4),
          Center(child: Text(user?.email ?? '')),
          const SizedBox(height: 18),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.verified_user_outlined),
                  title: Text('د دوکان حالت'),
                  trailing: Chip(
                    label: Text('Approved'),
                    backgroundColor: Color(0xFFE0F0E8),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.percent),
                  title: const Text('د QAMVIO Commission'),
                  trailing: Text('$commission%'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => supabase.auth.signOut(),
            icon: const Icon(Icons.logout),
            label: const Text('له حسابه ووځه'),
          ),
        ],
      ),
    );
  }
}

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: brandGreen),
            const SizedBox(height: 16),
            Text(message),
          ],
        ),
      ),
    );
  }
}

class ErrorScreen extends StatelessWidget {
  const ErrorScreen(
      {super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 52),
              const SizedBox(height: 12),
              const Text('ستونزه رامنځته شوه.',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('بیا هڅه وکړه')),
              TextButton(
                onPressed: () => supabase.auth.signOut(),
                child: const Text('Logout'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
).hasMatch(address)) {
      setState(() => error = 'لومړی صحیح ایمیل ولیکه.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      await supabase.auth.resetPasswordForEmail(
        address,
        redirectTo: AppConfig.authRedirectUrl,
      );
      setState(() => message =
          'که دا ایمیل حساب ولري، د پاسورډ بدلولو لینک به ورته ولېږل شي. Inbox او Spam وګوره.');
    } on AuthException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'د پاسورډ لینک ونه لېږل شو. بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resendVerification() async {
    final address = email.text.trim().toLowerCase();
    if (address.isEmpty) {
      setState(() => error = 'لومړی خپل ایمیل ولیکه.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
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
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.storefront_rounded,
                        size: 76, color: brandGreen),
                    const SizedBox(height: 14),
                    const Text(
                      'QAMVIO SELLER',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'د خپل دوکان مدیریت په یوه ځای کې',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      waitingForEmail
                          ? 'ایمیل تایید کړه'
                          : (registering ? 'د Seller حساب جوړ کړه' : 'Seller Login'),
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    if (registering && !waitingForEmail) ...[
                      TextFormField(
                        controller: name,
                        decoration:
                            const InputDecoration(labelText: 'بشپړ نوم'),
                        validator: (v) => (v == null || v.trim().length < 2)
                            ? 'خپل بشپړ نوم ولیکه.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (v) => (v == null ||
                              !RegExp(r'^[^@]+@[^@]+\.[^@]+$')
                                  .hasMatch(v.trim()))
                          ? 'صحیح ایمیل ولیکه.'
                          : null,
                    ),
                    if (!waitingForEmail) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: password,
                        obscureText: hidePassword,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                                () => hidePassword = !hidePassword),
                            icon: Icon(hidePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) {
                            return 'پاسورډ ولیکه.';
                          }
                          if (registering && !isStrongPassword(v)) {
                            return '۸+ توري، غټ/کوچنی حرف، شمېره او نښه وکاروه.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Text(busy
                            ? 'لږ صبر وکړه...'
                            : (registering ? 'حساب جوړ کړه' : 'Login')),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                  registering = !registering;
                                  error = null;
                                  message = null;
                                }),
                        child: Text(registering
                            ? 'حساب لرې؟ Login وکړه'
                            : 'نوی Seller یې؟ حساب جوړ کړه'),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      FilledButton.tonal(
                        onPressed: busy ? null : resendVerification,
                        child: Text(busy
                            ? 'لږ صبر وکړه...'
                            : 'د تایید لینک بیا ولېږه'),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          waitingForEmail = false;
                          registering = false;
                          message = null;
                          error = null;
                        }),
                        child: const Text('بېرته Login ته لاړ شه'),
                      ),
                    ],
                    if (message != null) ...[
                      const SizedBox(height: 12),
                      Text(message!,
                          style: const TextStyle(color: brandGreen)),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 18),
                    const Text(
                      'د Seller حساب فعالولو لپاره ایمیل باید تایید شي. د دوکان جوړولو غوښتنه به د QAMVIO له خوا وکتل شي.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SellerAccessGate extends StatefulWidget {
  const SellerAccessGate({super.key});

  @override
  State<SellerAccessGate> createState() => _SellerAccessGateState();
}

class _SellerAccessGateState extends State<SellerAccessGate> {
  late Future<List<Map<String, dynamic>>> shopsFuture;

  @override
  void initState() {
    super.initState();
    shopsFuture = loadSellerShops();
  }

  Future<List<Map<String, dynamic>>> loadSellerShops() async {
    // Existing backend grants seller access only to verified active accounts.
    await supabase.rpc('qm_request_seller_role');
    final result = await supabase.rpc('qm_my_shops');
    return List<Map<String, dynamic>>.from(result as List);
  }

  void reload() {
    setState(() => shopsFuture = loadSellerShops());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: shopsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LoadingScreen(message: 'ستا Seller حساب چمتو کېږي...');
        }
        if (snapshot.hasError) {
          return ErrorScreen(
            message: snapshot.error.toString(),
            onRetry: reload,
          );
        }
        final shops = snapshot.data ?? [];
        if (shops.isEmpty) {
          return ShopApplicationScreen(onSubmitted: reload);
        }
        final shop = shops.first;
        final status = shop['status']?.toString() ?? 'pending';
        if (status == 'pending') {
          return PendingShopScreen(shop: shop, onRefresh: reload);
        }
        if (status == 'suspended') {
          return SuspendedShopScreen(shop: shop, onRefresh: reload);
        }
        return SellerShell(shop: shop);
      },
    );
  }
}

class ShopApplicationScreen extends StatefulWidget {
  const ShopApplicationScreen({super.key, required this.onSubmitted});
  final VoidCallback onSubmitted;

  @override
  State<ShopApplicationScreen> createState() => _ShopApplicationScreenState();
}

class _ShopApplicationScreenState extends State<ShopApplicationScreen> {
  final formKey = GlobalKey<FormState>();
  final shopName = TextEditingController();
  final description = TextEditingController();
  final district = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Login required');
      await supabase.from('shops').insert({
        'owner_id': user.id,
        'name': shopName.text.trim(),
        'description': description.text.trim(),
        'district': district.text.trim(),
      });
      widget.onSubmitted();
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    shopName.dispose();
    description.dispose();
    district.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('د خپل دوکان ثبتول')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.add_business_rounded,
              size: 64, color: brandGreen),
          const SizedBox(height: 12),
          const Text(
            'QAMVIO ته ښه راغلاست، Seller!',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'د دوکان معلومات ولیکه. ستا غوښتنه به د تایید لپاره Admin ته ولېږل شي.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 24),
          Form(
            key: formKey,
            child: Column(
              children: [
                TextFormField(
                  controller: shopName,
                  decoration: const InputDecoration(labelText: 'د دوکان نوم'),
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'د دوکان نوم ولیکه.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: district,
                  decoration: const InputDecoration(
                      labelText: 'ولسوالۍ / District'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'ولسوالي ولیکه.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: description,
                  minLines: 3,
                  maxLines: 5,
                  decoration:
                      const InputDecoration(labelText: 'د دوکان پېژندنه'),
                ),
                const SizedBox(height: 18),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                        busy ? 'غوښتنه لېږل کېږي...' : 'د دوکان غوښتنه ولېږه'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PendingShopScreen extends StatelessWidget {
  const PendingShopScreen(
      {super.key, required this.shop, required this.onRefresh});
  final Map<String, dynamic> shop;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.hourglass_top_rounded,
                  color: Colors.orange, size: 72),
              const SizedBox(height: 16),
              const Text('د دوکان غوښتنه د تایید په انتظار کې ده',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(shop['name']?.toString() ?? '',
                  style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 20),
              FilledButton.tonal(
                onPressed: onRefresh,
                child: const Text('بیا وګوره'),
              ),
              TextButton(
                onPressed: () => supabase.auth.signOut(),
                child: const Text('له حسابه ووځه'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SuspendedShopScreen extends StatelessWidget {
  const SuspendedShopScreen(
      {super.key, required this.shop, required this.onRefresh});
  final Map<String, dynamic> shop;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.store_mall_directory_outlined,
                  color: Colors.red, size: 70),
              const SizedBox(height: 16),
              const Text('دا دوکان اوس مهال ځنډول شوی دی.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(shop['name']?.toString() ?? ''),
              const SizedBox(height: 18),
              OutlinedButton(
                  onPressed: onRefresh, child: const Text('بیا وګوره')),
              TextButton(
                onPressed: () => supabase.auth.signOut(),
                child: const Text('Logout'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SellerShell extends StatefulWidget {
  const SellerShell({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerShell> createState() => _SellerShellState();
}

class _SellerShellState extends State<SellerShell> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      SellerOverviewScreen(shop: widget.shop),
      SellerOrdersScreen(shop: widget.shop),
      SellerProductsScreen(shop: widget.shop),
      SellerWalletScreen(shop: widget.shop),
      SellerNotificationsScreen(),
      SellerProfileScreen(shop: widget.shop),
    ];
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) => setState(() => index = value),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined), label: 'ډشبورډ'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'فرمایشونه'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), label: 'محصولات'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined), label: 'والټ'),
          NavigationDestination(
              icon: Icon(Icons.notifications_none), label: 'خبرتیاوې'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'حساب'),
        ],
      ),
    );
  }
}

class SellerOverviewScreen extends StatefulWidget {
  const SellerOverviewScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerOverviewScreen> createState() => _SellerOverviewScreenState();
}

class _SellerOverviewScreenState extends State<SellerOverviewScreen> {
  late Future<Map<String, int>> summary;

  @override
  void initState() {
    super.initState();
    summary = loadSummary();
  }

  Future<Map<String, int>> loadSummary() async {
    final shopId = widget.shop['id'].toString();
    final productRows = await supabase
        .from('products')
        .select('id,deleted_at')
        .eq('shop_id', shopId);
    final orderRows = await supabase
        .from('orders')
        .select('id,status,total')
        .eq('shop_id', shopId);
    final products = List<Map<String, dynamic>>.from(productRows)
        .where((p) => p['deleted_at'] == null)
        .length;
    final orders = List<Map<String, dynamic>>.from(orderRows);
    final openOrders = orders
        .where((o) => !['delivered', 'cancelled', 'refunded']
            .contains(o['status']))
        .length;
    final sales = orders
        .where((o) => o['status'] == 'delivered')
        .fold<int>(0, (sum, o) => sum + ((o['total'] as num?)?.toInt() ?? 0));
    return {
      'products': products,
      'orders': orders.length,
      'open': openOrders,
      'sales': sales,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('QAMVIO SELLER',
            style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => summary = loadSummary()),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: brandGreen,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ښه راغلاست!',
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 4),
                  Text(
                    widget.shop['name']?.toString() ?? 'زما دوکان',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text('خپل محصولات او فرمایشونه دلته اداره کړه.',
                      style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            FutureBuilder<Map<String, int>>(
              future: summary,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text('ډشبورډ لوډ نه شو: ${snapshot.error}');
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final data = snapshot.data!;
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                            child: StatCard(
                                title: 'محصولات',
                                value: '${data['products']}',
                                icon: Icons.inventory_2_outlined)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: StatCard(
                                title: 'ټول فرمایشونه',
                                value: '${data['orders']}',
                                icon: Icons.receipt_long_outlined)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                            child: StatCard(
                                title: 'فعال فرمایشونه',
                                value: '${data['open']}',
                                icon: Icons.pending_actions_outlined)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: StatCard(
                                title: 'تحویل شوي پلور',
                                value: '${data['sales']} AFN',
                                icon: Icons.payments_outlined)),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            const Text('یادونه',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            const SizedBox(height: 8),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline, color: brandGreen),
                title: Text('د فرمایش Status یوازې په ټاکلي ترتیب بدل کړه.'),
                subtitle: Text(
                    'Placed → Accepted → Preparing → Ready. وروسته Delivery د Rider له خوا کېږي.'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard(
      {super.key,
      required this.title,
      required this.value,
      required this.icon});
  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: brandGreen, size: 25),
            const SizedBox(height: 12),
            Text(value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(title,
                style: const TextStyle(color: Colors.black54, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class SellerOrdersScreen extends StatefulWidget {
  const SellerOrdersScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerOrdersScreen> createState() => _SellerOrdersScreenState();
}

class _SellerOrdersScreenState extends State<SellerOrdersScreen> {
  late Future<List<Map<String, dynamic>>> orders;
  String statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    orders = loadOrders();
  }

  Future<List<Map<String, dynamic>>> loadOrders() async {
    final rows = await supabase
        .from('orders')
        .select(
            'id,order_no,buyer_name,status,total,subtotal,delivery_fee,placed_at,delivery_address_label,delivery_province,delivery_district,delivery_street,payment_method,payment_status,note,order_items(product_name,qty,unit_price,line_total)')
        .eq('shop_id', widget.shop['id'].toString())
        .order('placed_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> advanceOrder(Map<String, dynamic> order) async {
    final current = order['status']?.toString() ?? '';
    final next = switch (current) {
      'placed' => 'accepted',
      'accepted' => 'preparing',
      'preparing' => 'ready',
      _ => '',
    };
    if (next.isEmpty) return;
    try {
      await supabase.rpc('qm_seller_update_order_status', params: {
        'p_order_id': order['id'].toString(),
        'p_new_status': next,
        'p_note': 'Updated from QAMVIO SELLER',
      });
      if (mounted) {
        setState(() => orders = loadOrders());
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('د فرمایش حالت بدل شو.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('بدلون ناکام شو: $e')));
      }
    }
  }

  String statusText(String status) => switch (status) {
        'placed' => 'نوی فرمایش',
        'accepted' => 'منل شوی',
        'preparing' => 'چمتو کېږي',
        'ready' => 'د لېږلو لپاره تیار',
        'out_for_delivery' => 'په لاره کې',
        'delivered' => 'تحویل شوی',
        'cancelled' => 'لغوه شوی',
        'refunded' => 'بېرته ورکړل شوی',
        _ => status,
      };

  String nextText(String status) => switch (status) {
        'placed' => 'فرمایش ومنه',
        'accepted' => 'چمتو کول پیل کړه',
        'preparing' => 'Ready وټاکه',
        _ => '',
      };

  Widget orderFilterChip(String value, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: statusFilter == value,
        onSelected: (_) => setState(() => statusFilter = value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('د مشتریانو فرمایشونه')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: orders,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('فرمایشونه لوډ نه شول: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('تر اوسه فرمایش نشته.'));
          }
          final visibleRows = statusFilter == 'all'
              ? rows
              : rows.where((order) => order['status'] == statusFilter).toList();
          return RefreshIndicator(
            onRefresh: () async => setState(() => orders = loadOrders()),
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: visibleRows.length + 1 + (visibleRows.isEmpty ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          orderFilterChip('all', 'ټول'),
                          orderFilterChip('placed', 'نوي'),
                          orderFilterChip('accepted', 'منل شوي'),
                          orderFilterChip('preparing', 'چمتو کېږي'),
                          orderFilterChip('ready', 'تیار'),
                          orderFilterChip('out_for_delivery', 'په لاره'),
                          orderFilterChip('delivered', 'تحویل شوي'),
                          orderFilterChip('cancelled', 'لغوه شوي'),
                        ],
                      ),
                    ),
                  );
                }
                if (visibleRows.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: Text('په دې حالت کې فرمایش نشته.')),
                  );
                }
                final order = visibleRows[index - 1];
                final status = order['status'].toString();
                final items = List<Map<String, dynamic>>.from(
                    (order['order_items'] as List?) ?? []);
                final next = nextText(status);
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ExpansionTile(
                    title: Text('Order ${order['order_no']}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${statusText(status)} • ${order['total']} AFN'),
                    childrenPadding:
                        const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      ...items.map((item) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(item['product_name'].toString()),
                            subtitle: Text(
                                '${item['qty']} × ${item['unit_price']} AFN'),
                            trailing: Text('${item['line_total']} AFN'),
                          )),
                      const Divider(),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'د پېرودونکي نوم: ${(order['buyer_name'] ?? 'مشتری').toString()}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'د سپارلو پته: ${order['delivery_address_label'] ?? 'پته'}',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '${order['delivery_province'] ?? ''}، ${order['delivery_district'] ?? ''}، ${order['delivery_street'] ?? ''}',
                              textAlign: TextAlign.right,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('د توکو بیه: ${order['subtotal']} AFN'),
                            Text('Delivery: ${order['delivery_fee']} AFN'),
                            Text(
                              'د پیسو طریقه: ${order['payment_method'] == 'cod' ? 'د سپارلو پر مهال نغدې' : order['payment_method']}',
                            ),
                            Text('د تادیې حالت: ${order['payment_status']}'),
                            Text(
                              'ټولټال: ${order['total']} AFN',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            if ((order['note'] ?? '').toString().isNotEmpty)
                              Text('د مشتری یادښت: ${order['note']}'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (next.isNotEmpty)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () => advanceOrder(order),
                            child: Text(next),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class SellerProductsScreen extends StatefulWidget {
  const SellerProductsScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerProductsScreen> createState() => _SellerProductsScreenState();
}

class _SellerProductsScreenState extends State<SellerProductsScreen> {
  late Future<List<Map<String, dynamic>>> products;

  @override
  void initState() {
    super.initState();
    products = loadProducts();
  }

  Future<List<Map<String, dynamic>>> loadProducts() async {
    final rows = await supabase
        .from('products')
        .select(
            'id,name,description,unit,price,stock_qty,weight_kg,is_listed,deleted_at,product_images(url)')
        .eq('shop_id', widget.shop['id'].toString())
        .order('updated_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows)
        .where((p) => p['deleted_at'] == null)
        .toList();
  }

  void refreshProducts() {
    setState(() => products = loadProducts());
  }

  Future<void> addProduct() async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AddProductDialog(shopId: widget.shop['id'].toString()),
    );
    if (saved == true && mounted) refreshProducts();
  }

  Future<void> editProduct(Map<String, dynamic> product) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditProductDialog(
        shopId: widget.shop['id'].toString(),
        product: product,
      ),
    );
    if (saved == true && mounted) refreshProducts();
  }

  Future<void> deleteProduct(Map<String, dynamic> product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('محصول حذفول؟'),
        content: Text('آیا غواړې «${product['name']}» له پلور څخه لرې کړې؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('نه'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('هو، حذف یې کړه'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await supabase.rpc('qm_seller_soft_delete_product', params: {
        'p_product_id': product['id'].toString(),
      });
      if (mounted) {
        refreshProducts();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('محصول له لېست څخه لرې شو.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('محصول حذف نه شو: $e')),
        );
      }
    }
  }

  Future<void> addStock(Map<String, dynamic> product) async {
    final controller = TextEditingController();
    final amount = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Stock زیات کړه: ${product['name']}'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'مقدار'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('لغوه'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
                dialogContext, double.tryParse(controller.text.trim())),
            child: const Text('ثبت کړه'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (amount == null || amount <= 0) return;
    try {
      await supabase.rpc('qm_seller_adjust_stock', params: {
        'p_product_id': product['id'].toString(),
        'p_delta': amount,
        'p_note': 'Stock added from QAMVIO SELLER',
      });
      if (mounted) {
        refreshProducts();
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Stock تازه شو.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Stock بدل نه شو: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('زما محصولات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addProduct,
        backgroundColor: brandGreen,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('نوی محصول'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: products,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('محصولات لوډ نه شول: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('تر اوسه محصول نه دی ثبت شوی.'));
          }
          return RefreshIndicator(
            onRefresh: () async => refreshProducts(),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final product = rows[index];
                final images = (product['product_images'] as List?) ?? [];
                final image = images.isNotEmpty ? images.first['url'] : null;
                final listed = product['is_listed'] == true;
                return Card(
                  child: ListTile(
                    leading: image == null
                        ? const CircleAvatar(
                            child: Icon(Icons.inventory_2_outlined))
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(image.toString(),
                                width: 54,
                                height: 54,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.image_not_supported))),
                    title: Text(product['name'].toString()),
                    subtitle: Text(
                        '${product['price']} AFN • Stock: ${product['stock_qty']} • ${product['unit']} • ${listed ? 'په بازار کې' : 'پټ شوی'}'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') editProduct(product);
                        if (action == 'stock') addStock(product);
                        if (action == 'delete') deleteProduct(product);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: 'edit',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.edit_outlined),
                              title: Text('Edit محصول'),
                            )),
                        PopupMenuItem(
                            value: 'stock',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.add_box_outlined),
                              title: Text('Stock زیات کړه'),
                            )),
                        PopupMenuItem(
                            value: 'delete',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.delete_outline, color: Colors.red),
                              title: Text('حذفول'),
                            )),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class EditProductDialog extends StatefulWidget {
  const EditProductDialog({
    super.key,
    required this.shopId,
    required this.product,
  });
  final String shopId;
  final Map<String, dynamic> product;

  @override
  State<EditProductDialog> createState() => _EditProductDialogState();
}

class _EditProductDialogState extends State<EditProductDialog> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController name;
  late final TextEditingController description;
  late final TextEditingController price;
  late final TextEditingController weight;
  late String unit;
  late bool isListed;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.product['name']?.toString() ?? '');
    description = TextEditingController(
        text: widget.product['description']?.toString() ?? '');
    price = TextEditingController(
        text: widget.product['price']?.toString() ?? '');
    weight = TextEditingController(
        text: widget.product['weight_kg']?.toString() ?? '0');
    unit = widget.product['unit']?.toString() ?? 'piece';
    isListed = widget.product['is_listed'] == true;
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await supabase.from('products').update({
        'name': name.text.trim(),
        'description': description.text.trim(),
        'price': int.parse(price.text.trim()),
        'unit': unit,
        'weight_kg': double.parse(weight.text.trim()),
        'is_listed': isListed,
      }).eq('id', widget.product['id'].toString())
        .eq('shop_id', widget.shopId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    price.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('محصول Edit کړه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'د محصول نوم'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'د محصول نوم ولیکه.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: description,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'تشریح'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'بیه (AFN)'),
                  validator: (v) {
                    final value = int.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سمه بیه ولیکه.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: unit,
                  decoration: const InputDecoration(labelText: 'واحد'),
                  items: const [
                    DropdownMenuItem(value: 'piece', child: Text('Piece')),
                    DropdownMenuItem(value: 'carton', child: Text('Carton')),
                    DropdownMenuItem(value: 'kg', child: Text('KG')),
                  ],
                  onChanged: (v) => setState(() => unit = v ?? 'piece'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: weight,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'وزن (KG)'),
                  validator: (v) {
                    final value = double.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سم وزن ولیکه.'
                        : null;
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: isListed,
                  onChanged: (v) => setState(() => isListed = v),
                  title: const Text('په QAMVIO MARKET کې ښکاره کول'),
                ),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('لغوه'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? 'ثبتېږي...' : 'بدلونونه Save کړه'),
        ),
      ],
    );
  }
}

class AddProductDialog extends StatefulWidget {
  const AddProductDialog({super.key, required this.shopId});
  final String shopId;

  @override
  State<AddProductDialog> createState() => _AddProductDialogState();
}

class _AddProductDialogState extends State<AddProductDialog> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final description = TextEditingController();
  final price = TextEditingController();
  final stock = TextEditingController(text: '0');
  final weight = TextEditingController(text: '0');
  String unit = 'piece';
  String? categoryId;
  XFile? image;
  bool busy = false;
  String? error;
  List<Map<String, dynamic>> categories = [];

  @override
  void initState() {
    super.initState();
    loadCategories();
  }

  Future<void> loadCategories() async {
    try {
      final rows = await supabase
          .from('categories')
          .select('id,name_ps,name_fa,name_ur,name_en')
          .eq('is_active', true)
          .order('name_en');
      if (mounted) {
        setState(() => categories = List<Map<String, dynamic>>.from(rows));
      }
    } catch (_) {
      // Category is optional in the existing products schema.
    }
  }

  Future<void> chooseImage() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1600,
    );
    if (picked != null && mounted) setState(() => image = picked);
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final inserted = await supabase
          .from('products')
          .insert({
            'shop_id': widget.shopId,
            'category_id': categoryId,
            'name': name.text.trim(),
            'description': description.text.trim(),
            'unit': unit,
            'price': int.parse(price.text.trim()),
            'stock_qty': 0,
            'weight_kg': double.tryParse(weight.text.trim()) ?? 0,
            'is_listed': true,
          })
          .select('id')
          .single();
      final productId = inserted['id'].toString();

      final initialStock = double.tryParse(stock.text.trim()) ?? 0;
      if (initialStock > 0) {
        await supabase.rpc('qm_seller_adjust_stock', params: {
          'p_product_id': productId,
          'p_delta': initialStock,
          'p_note': 'Initial stock from QAMVIO SELLER',
        });
      }

      if (image != null) {
        try {
          final isPng = image!.name.toLowerCase().endsWith('.png');
          final extension = isPng ? 'png' : 'jpg';
          final contentType = isPng ? 'image/png' : 'image/jpeg';
          final path =
              '${widget.shopId}/$productId/${DateTime.now().microsecondsSinceEpoch}.$extension';
          await supabase.storage.from('product-media').uploadBinary(
                path,
                await image!.readAsBytes(),
                fileOptions: FileOptions(
                  contentType: contentType,
                  upsert: false,
                ),
              );
          final publicUrl =
              supabase.storage.from('product-media').getPublicUrl(path);
          await supabase.from('product_images').insert({
            'product_id': productId,
            'url': publicUrl,
            'sort_order': 0,
          });
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('محصول ثبت شو، خو انځور اپلوډ نه شو.')));
          }
        }
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    price.dispose();
    stock.dispose();
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('نوی محصول ثبت کړه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'د محصول نوم'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'د محصول نوم ولیکه.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: description,
                  minLines: 2,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(labelText: 'تشریح (اختیاري)'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'بیه (AFN)'),
                  validator: (v) {
                    final value = int.tryParse((v ?? '').trim());
                    return value == null || value <= 0
                        ? 'سمه بیه ولیکه.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: unit,
                  decoration: const InputDecoration(labelText: 'واحد'),
                  items: const [
                    DropdownMenuItem(value: 'piece', child: Text('Piece')),
                    DropdownMenuItem(value: 'carton', child: Text('Carton')),
                    DropdownMenuItem(value: 'kg', child: Text('KG')),
                  ],
                  onChanged: (v) => setState(() => unit = v ?? 'piece'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: stock,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'لومړنی Stock'),
                  validator: (v) {
                    final value = double.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سم مقدار ولیکه.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: weight,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'وزن (KG، اختیاري)'),
                  validator: (v) {
                    final value = double.tryParse((v ?? '').trim());
                    return value == null || value < 0
                        ? 'سم وزن ولیکه.'
                        : null;
                  },
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    value: categoryId,
                    decoration:
                        const InputDecoration(labelText: 'کټګوري (اختیاري)'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('کټګوري نه ده ټاکل شوې')),
                      ...categories.map((c) => DropdownMenuItem<String?>(
                            value: c['id'].toString(),
                            child: Text((c['name_ps'] ??
                                    c['name_fa'] ??
                                    c['name_en'])
                                .toString()),
                          )),
                    ],
                    onChanged: (v) => setState(() => categoryId = v),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy ? null : chooseImage,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(image == null
                      ? 'د محصول انځور انتخاب کړه'
                      : 'انځور انتخاب شو'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('لغوه'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? 'ثبتېږي...' : 'محصول ثبت کړه'),
        ),
      ],
    );
  }
}

class SellerWalletScreen extends StatefulWidget {
  const SellerWalletScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerWalletScreen> createState() => _SellerWalletScreenState();
}

class _SellerWalletScreenState extends State<SellerWalletScreen> {
  late Future<WalletSnapshot> snapshot;

  @override
  void initState() {
    super.initState();
    snapshot = loadWallet();
  }

  Future<WalletSnapshot> loadWallet() async {
    final shopId = widget.shop['id'].toString();
    final balanceRow = await supabase
        .from('shop_wallet_balances')
        .select('balance')
        .eq('shop_id', shopId)
        .maybeSingle();
    final payoutRows = await supabase
        .from('payouts')
        .select('id,amount,method,status,requested_at,paid_at,note')
        .eq('shop_id', shopId)
        .order('requested_at', ascending: false)
        .limit(50);
    final transactionRows = await supabase
        .from('wallet_transactions')
        .select('id,type,amount,description,created_at')
        .eq('shop_id', shopId)
        .order('created_at', ascending: false)
        .limit(50);
    final payouts = List<Map<String, dynamic>>.from(payoutRows);
    final transactions = List<Map<String, dynamic>>.from(transactionRows);
    final balance = (balanceRow?['balance'] as num?)?.toInt() ?? 0;
    final reserved = payouts
        .where((p) => p['status'] == 'requested')
        .fold<int>(0, (sum, p) => sum + ((p['amount'] as num?)?.toInt() ?? 0));
    return WalletSnapshot(
      balance: balance,
      reserved: reserved,
      available: balance - reserved,
      payouts: payouts,
      transactions: transactions,
    );
  }

  void refreshWallet() {
    setState(() => snapshot = loadWallet());
  }

  Future<void> requestPayout(int available) async {
    final requested = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PayoutRequestDialog(
        shopId: widget.shop['id'].toString(),
        availableBalance: available,
      ),
    );
    if (requested == true && mounted) {
      refreshWallet();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('د پیسو ایستلو غوښتنه ثبت شوه.')),
      );
    }
  }

  String transactionLabel(String type) => switch (type) {
        'sale' => 'د فرمایش پلور',
        'commission' => 'د QAMVIO کمېشن',
        'payout' => 'د پیسو ایستل',
        'refund' => 'Refund',
        'delivery_fee' => 'Delivery Fee',
        'adjustment' => 'Balance Adjustment',
        _ => type,
      };

  String payoutStatus(String status) => switch (status) {
        'requested' => 'د تایید په انتظار',
        'paid' => 'ورکړل شوي',
        'rejected' => 'رد شوي',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Seller Wallet')),
      body: FutureBuilder<WalletSnapshot>(
        future: snapshot,
        builder: (context, state) {
          if (state.hasError) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text('Wallet لوډ نه شو: ${state.error}'),
            ));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = state.data!;
          return RefreshIndicator(
            onRefresh: () async => refreshWallet(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: brandGreen,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('د دوکان ټول Wallet Balance',
                          style: TextStyle(color: Colors.white70)),
                      const SizedBox(height: 8),
                      Text('${data.balance} AFN',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w900)),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _WalletAmount(
                              label: 'د ایستلو وړ',
                              amount: data.available,
                            ),
                          ),
                          Expanded(
                            child: _WalletAmount(
                              label: 'Reserved',
                              amount: data.reserved,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: data.available > 0
                        ? () => requestPayout(data.available)
                        : null,
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('د پیسو ایستلو غوښتنه'),
                  ),
                ),
                const SizedBox(height: 22),
                const Text('د Payout تاریخچه',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (data.payouts.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.history),
                      title: Text('تر اوسه د پیسو ایستلو غوښتنه نشته.'),
                    ),
                  )
                else
                  ...data.payouts.map((p) => Card(
                        child: ListTile(
                          leading: Icon(
                            p['status'] == 'paid'
                                ? Icons.check_circle_outline
                                : (p['status'] == 'rejected'
                                    ? Icons.cancel_outlined
                                    : Icons.hourglass_top),
                            color: p['status'] == 'paid'
                                ? brandGreen
                                : (p['status'] == 'rejected'
                                    ? Colors.red
                                    : Colors.orange),
                          ),
                          title: Text('${p['amount']} AFN • ${p['method']}'),
                          subtitle: Text(
                              '${payoutStatus(p['status'].toString())} • ${p['requested_at']}${p['note'] == null ? '' : '\n${p['note']}'}'),
                          isThreeLine: p['note'] != null,
                        ),
                      )),
                const SizedBox(height: 22),
                const Text('Wallet Transactions',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (data.transactions.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.receipt_long_outlined),
                      title: Text('تر اوسه مالي معامله نشته.'),
                    ),
                  )
                else
                  ...data.transactions.map((t) {
                    final amount = (t['amount'] as num?)?.toInt() ?? 0;
                    final positive = amount >= 0;
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          positive
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded,
                          color: positive ? brandGreen : Colors.red,
                        ),
                        title: Text(transactionLabel(t['type'].toString())),
                        subtitle: Text(
                            '${t['description'] ?? ''} • ${t['created_at']}'),
                        trailing: Text(
                          '${positive ? '+' : ''}${amount} AFN',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: positive ? brandGreen : Colors.red,
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }
}

class WalletSnapshot {
  const WalletSnapshot({
    required this.balance,
    required this.reserved,
    required this.available,
    required this.payouts,
    required this.transactions,
  });
  final int balance;
  final int reserved;
  final int available;
  final List<Map<String, dynamic>> payouts;
  final List<Map<String, dynamic>> transactions;
}

class _WalletAmount extends StatelessWidget {
  const _WalletAmount({required this.label, required this.amount});
  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 4),
        Text('${amount} AFN',
            style: const TextStyle(
                color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

class PayoutRequestDialog extends StatefulWidget {
  const PayoutRequestDialog({
    super.key,
    required this.shopId,
    required this.availableBalance,
  });
  final String shopId;
  final int availableBalance;

  @override
  State<PayoutRequestDialog> createState() => _PayoutRequestDialogState();
}

class _PayoutRequestDialogState extends State<PayoutRequestDialog> {
  final formKey = GlobalKey<FormState>();
  final amount = TextEditingController();
  final details = TextEditingController();
  String method = 'Hawala';
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await supabase.rpc('qm_seller_request_payout', params: {
        'p_shop_id': widget.shopId,
        'p_amount': int.parse(amount.text.trim()),
        'p_method': method,
        'p_note': details.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    amount.dispose();
    details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('د پیسو ایستلو غوښتنه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('Available: ${widget.availableBalance} AFN'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'مقدار (AFN)'),
                  validator: (v) {
                    final value = int.tryParse((v ?? '').trim());
                    if (value == null || value <= 0) return 'سم مقدار ولیکه.';
                    if (value > widget.availableBalance) {
                      return 'مقدار له موجود Balance څخه زیات دی.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: method,
                  decoration:
                      const InputDecoration(labelText: 'د پیسو ترلاسه کولو طریقه'),
                  items: const [
                    DropdownMenuItem(value: 'Hawala', child: Text('Hawala')),
                    DropdownMenuItem(
                        value: 'Bank transfer', child: Text('Bank transfer')),
                    DropdownMenuItem(
                        value: 'Mobile wallet', child: Text('Mobile wallet')),
                    DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (v) => setState(() => method = v ?? 'Hawala'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: details,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'د حساب / ترلاسه کوونکي معلومات',
                    hintText: 'شمېره، نوم یا نور اړین معلومات',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'د پیسو ترلاسه کولو معلومات ولیکه.'
                      : null,
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('لغوه'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'لېږل کېږي...' : 'غوښتنه ولېږه'),
        ),
      ],
    );
  }
}

class SellerNotificationsScreen extends StatefulWidget {
  const SellerNotificationsScreen({super.key});

  @override
  State<SellerNotificationsScreen> createState() =>
      _SellerNotificationsScreenState();
}

class _SellerNotificationsScreenState extends State<SellerNotificationsScreen> {
  late Future<List<Map<String, dynamic>>> notifications;

  @override
  void initState() {
    super.initState();
    notifications = loadNotifications();
  }

  Future<List<Map<String, dynamic>>> loadNotifications() async {
    final userId = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('notifications')
        .select('id,title,body,is_read,created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  void refreshNotifications() {
    setState(() => notifications = loadNotifications());
  }

  Future<void> markRead(Map<String, dynamic> notification) async {
    if (notification['is_read'] == true) return;
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('id', notification['id'].toString())
          .eq('user_id', supabase.auth.currentUser!.id);
      if (mounted) refreshNotifications();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خبرتیا لوستل شوې نه شوه: $e')),
        );
      }
    }
  }

  Future<void> markAllRead() async {
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('user_id', supabase.auth.currentUser!.id)
          .eq('is_read', false);
      if (mounted) refreshNotifications();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خبرتیاوې تازه نه شوې: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('خبرتیاوې'),
        actions: [
          TextButton(
            onPressed: markAllRead,
            child: const Text('ټولې لوستل شوې وټاکه'),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: notifications,
        builder: (context, state) {
          if (state.hasError) {
            return Center(child: Text('خبرتیاوې لوډ نه شوې: ${state.error}'));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = state.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('اوس مهال نوې خبرتیا نشته.'));
          }
          return RefreshIndicator(
            onRefresh: () async => refreshNotifications(),
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final item = rows[index];
                final read = item['is_read'] == true;
                return Card(
                  color: read ? Colors.white : const Color(0xFFEAF5EF),
                  child: ListTile(
                    onTap: () => markRead(item),
                    leading: Icon(
                      read
                          ? Icons.notifications_none
                          : Icons.notifications_active,
                      color: brandGreen,
                    ),
                    title: Text(
                      item['title'].toString(),
                      style: TextStyle(
                          fontWeight:
                              read ? FontWeight.normal : FontWeight.bold),
                    ),
                    subtitle: Text(
                        '${item['body']}\n${item['created_at']}'),
                    isThreeLine: true,
                    trailing: read
                        ? null
                        : const Icon(Icons.circle,
                            color: brandGreen, size: 9),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class SellerProfileScreen extends StatelessWidget {
  const SellerProfileScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  Widget build(BuildContext context) {
    final user = supabase.auth.currentUser;
    final commission = (shop['commission_pct'] as num?)?.toString() ?? '0';
    return Scaffold(
      appBar: AppBar(title: const Text('Seller حساب')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const CircleAvatar(
            radius: 42,
            backgroundColor: Color(0xFFE0F0E8),
            child: Icon(Icons.storefront, color: brandGreen, size: 42),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(shop['name']?.toString() ?? 'زما دوکان',
                style:
                    const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 4),
          Center(child: Text(user?.email ?? '')),
          const SizedBox(height: 18),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.verified_user_outlined),
                  title: Text('د دوکان حالت'),
                  trailing: Chip(
                    label: Text('Approved'),
                    backgroundColor: Color(0xFFE0F0E8),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.percent),
                  title: const Text('د QAMVIO Commission'),
                  trailing: Text('$commission%'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => supabase.auth.signOut(),
            icon: const Icon(Icons.logout),
            label: const Text('له حسابه ووځه'),
          ),
        ],
      ),
    );
  }
}

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: brandGreen),
            const SizedBox(height: 16),
            Text(message),
          ],
        ),
      ),
    );
  }
}

class ErrorScreen extends StatelessWidget {
  const ErrorScreen(
      {super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 52),
              const SizedBox(height: 12),
              const Text('ستونزه رامنځته شوه.',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('بیا هڅه وکړه')),
              TextButton(
                onPressed: () => supabase.auth.signOut(),
                child: const Text('Logout'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
