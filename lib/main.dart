import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/app_config.dart';
import 'package:qamvio_core/auth_error_message.dart';
import 'core/secure_auth_storage.dart';
import 'core/delivery_pricing.dart';
import 'state/cart_store.dart';
import 'state/order_tracking.dart';
import 'package:qamvio_core/password_policy.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabasePublishableKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureAuthStorage(),
      ),
    );
    runApp(ChangeNotifierProvider(
      create: (_) => CartStore(),
      child: const QamvioApp(),
    ));
  } catch (_) {
    runApp(const SupabaseStartupErrorApp());
  }
}

final supabase = Supabase.instance.client;

class SupabaseStartupErrorApp extends StatelessWidget {
  const SupabaseStartupErrorApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'QAMVIO له سرور سره وصل نه شو. انټرنېټ وګوره او اپلیکیشن بیا خلاص کړه.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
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

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<AuthState>? _authSubscription;
  bool _passwordRecoveryActive = false;
  bool _authStreamUnavailable = false;

  @override
  void initState() {
    super.initState();
    _listenToAuthChanges();
  }

  void _listenToAuthChanges() {
    _authSubscription?.cancel();
    _authSubscription = supabase.auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        setState(() {
          _authStreamUnavailable = false;
          if (state.event == AuthChangeEvent.passwordRecovery) {
            _passwordRecoveryActive = true;
          } else if (state.event == AuthChangeEvent.signedOut) {
            _passwordRecoveryActive = false;
          }
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        if (supabase.auth.currentSession == null) {
          setState(() => _authStreamUnavailable = true);
        } else {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('د حساب اړیکه لنډمهاله ستونزه لري. انټرنېټ وګوره.'),
            ),
          );
        }
      },
    );
  }

  void _continueToLogin() {
    if (mounted) setState(() => _authStreamUnavailable = false);
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_passwordRecoveryActive) return const PasswordRecoveryScreen();
    if (_authStreamUnavailable && supabase.auth.currentSession == null) {
      return AuthConnectionErrorScreen(onContinue: _continueToLogin);
    }
    return supabase.auth.currentSession == null
        ? const EmailAuthScreen()
        : const MarketShell();
  }
}

class AuthConnectionErrorScreen extends StatelessWidget {
  const AuthConnectionErrorScreen({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_outlined,
                      size: 58, color: Colors.orange),
                  const SizedBox(height: 16),
                  const Text(
                    'د حساب له سرور سره اړیکه نشته.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'انټرنېټ وګوره. بیا Login ته لاړ شه او هڅه وکړه.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: onContinue,
                    child: const Text('Login ته دوام ورکړه'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}



Future<void> openQamvioPrivacyPolicy(BuildContext context) async {
  final uri = Uri.parse(
    'https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/qamvio-account-deletion?page=privacy',
  );
  try {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('د محرمیت پاڼه پرانیستل نه شوه. info@qamvio.com ته ولیکئ.')),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('د محرمیت پاڼه پرانیستل نه شوه. info@qamvio.com ته ولیکئ.')),
      );
    }
  }
}

Future<void> requestAccountDeletion(BuildContext context, String appName) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('د حساب د حذف غوښتنه'),
      content: const Text(
        'ایا غواړئ د خپل QAMVIO حساب د حذف غوښتنه ثبت کړئ؟ '
        'دا غوښتنه د ملاتړ ټیم ته استول کېږي. د هویت له تایید او د خلاصو فرمایشونو '
        'او مالي موضوعاتو له ارزونې وروسته به پروسس شي. حساب په دې تڼۍ سمدستي نه حذف کېږي.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('بېرته'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('غوښتنه ثبت کړه'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  try {
    final response = await supabase.functions.invoke(
      'qamvio-account-deletion',
      body: {'action': 'app-request', 'app_name': appName},
    );
    final data = response.data;
    if (data is! Map || data['ok'] != true) {
      throw StateError('Account deletion request was not accepted.');
    }
    final requestId = data['request_id']?.toString();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            requestId == null
                ? 'ستاسو د حذف غوښتنه مخکې ثبت شوې ده. د مرستې لپاره info@qamvio.com ته ولیکئ.'
                : 'غوښتنه ثبت شوه. د غوښتنې شمېره: $requestId',
          ),
          duration: const Duration(seconds: 7),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('غوښتنه ثبت نه شوه. مهرباني وکړئ info@qamvio.com ته ولیکئ.'),
        ),
      );
    }
  }
}

Future<void> signOutWithFeedback(BuildContext context) async {
  try {
    await supabase.auth.signOut();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('له حسابه وتل بشپړ نه شول. بیا هڅه وکړه.')),
      );
    }
  }
}

class EmailAuthScreen extends StatefulWidget {
  const EmailAuthScreen({super.key});

  @override
  State<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends State<EmailAuthScreen> {
  final fullName = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  bool isRegister = false;
  bool busy = false;
  bool hidePassword = true;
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
    if (isRegister && fullName.text.trim().length < 2) {
      setState(() => error = 'مهرباني وکړئ خپل بشپړ نوم ولیکئ.');
      return;
    }
    if (secret.isEmpty) {
      setState(() => error = 'مهرباني وکړئ پاسورډ ولیکئ.');
      return;
    }
    final strongPassword = PasswordPolicy.isStrong(secret);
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
          data: {
            'full_name': fullName.text.trim(),
            'language': 'ps',
          },
        );
        if (!mounted) return;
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
      if (mounted) setState(() => error = authErrorMessage(e.message));
    } catch (_) {
      if (mounted) setState(() => error = 'اوس مهال غوښتنه بشپړه نه شوه. بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> sendPasswordReset() async {
    final address = email.text.trim().toLowerCase();
    if (address.isEmpty || !address.contains('@')) {
      setState(() => error = 'لومړی صحیح ایمیل ولیکه.');
      return;
    }
    setState(() { busy = true; error = null; message = null; });
    try {
      await supabase.auth.resetPasswordForEmail(
        address,
        redirectTo: AppConfig.authRedirectUrl,
      );
      if (!mounted) return;
      setState(() => message =
          'که دا ایمیل حساب ولري، د پاسورډ بدلولو لینک به ورته ولېږل شي. Inbox او Spam وګوره.');
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authErrorMessage(e.message));
    } catch (_) {
      if (mounted) setState(() => error = 'د پاسورډ لینک ونه لېږل شو. بیا هڅه وکړه.');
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
      if (!mounted) return;
      setState(() => message = 'د تایید لینک بیا ولېږل شو. خپل ایمیل وګوره.');
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authErrorMessage(e.message));
    } catch (_) {
      if (mounted) setState(() => error = 'د تایید لینک بیا لېږل ناکام شول.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    fullName.dispose();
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
              if (isRegister && !waitingForVerification) ...[
                TextField(
                  controller: fullName,
                  textDirection: TextDirection.rtl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'بشپړ نوم',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
              ],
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
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(busy ? 'لږ صبر وکړئ...' : (isRegister ? 'حساب جوړ کړه' : 'Login')),
                ),
                if (!isRegister)
                  TextButton(
                    onPressed: busy ? null : sendPasswordReset,
                    child: const Text('پاسورډ دې هېر شوی؟'),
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

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({super.key});

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final formKey = GlobalKey<FormState>();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();
  bool busy = false;
  bool hidePassword = true;
  bool passwordUpdated = false;
  String? error;

  Future<void> returnToLogin() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await supabase.auth.signOut();
    } catch (_) {
      if (mounted) {
        setState(() => error = 'پاسورډ بدل شوی؛ خو له حسابه وتل ونه شول. بیا هڅه وکړه.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> savePassword() async {
    if (!formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() { busy = true; error = null; });
    try {
      await supabase.auth.updateUser(
        UserAttributes(password: password.text),
      );
      if (!mounted) return;
      setState(() { passwordUpdated = true; error = null; });
      try {
        await supabase.auth.signOut();
      } catch (_) {
        if (mounted) {
          setState(() => error = 'پاسورډ بدل شو. د Login لپاره لاندې تڼۍ ووهه.');
        }
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authErrorMessage(e.message));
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('نوی پاسورډ جوړ کړه')),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_reset, size: 64, color: Color(0xFF176B52)),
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
                        onPressed: () => setState(() => hidePassword = !hidePassword),
                        icon: Icon(hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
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
                    decoration: const InputDecoration(labelText: 'پاسورډ بیا ولیکه'),
                    validator: (value) => value != password.text
                        ? 'دواړه پاسورډونه یو شان نه دي.'
                        : null,
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 20),
                  if (passwordUpdated)
                    FilledButton(
                      onPressed: busy ? null : returnToLogin,
                      child: Text(busy ? 'لږ صبر وکړه...' : 'Login ته ستانه شه'),
                    )
                  else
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
    final pages = const [
      HomeScreen(),
      CategoriesScreen(),
      CartScreen(),
      BuyerOrdersScreen(),
      ProfileScreen(),
    ];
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
          const NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'فرمایشونه'),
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
  String? selectedCategoryId;

  Future<List<Map<String, dynamic>>> loadProducts() async {
    final rows = await supabase.from('products')
      .select('id,shop_id,category_id,name,description,unit,price,stock_qty,weight_kg,is_listed,updated_at,deleted_at,product_images(url)')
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
    appBar: AppBar(
      title: const Text('QAMVIO MARKET',
        style: TextStyle(fontWeight: FontWeight.w900)),
      actions: [
        IconButton(
          tooltip: 'خبرتیاوې',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const BuyerNotificationsScreen()),
          ),
          icon: const Icon(Icons.notifications_none),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () async {
        setState(() { products = loadProducts(); categories = loadCategories(); });
        await Future.wait([products, categories]);
      },
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 17, 16, 17),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF176B52), Color(0xFF25866A)],
              begin: Alignment.topRight, end: Alignment.bottomLeft),
            borderRadius: BorderRadius.circular(18)),
          child: const Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('ښه راغلاست!', style: TextStyle(
                  color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                SizedBox(height: 5),
                Text('ښه انتخابونه، مناسب قیمتونه.', style: TextStyle(color: Colors.white70)),
              ])),
            Icon(Icons.shopping_bag_outlined, color: Colors.white, size: 38),
          ]),
        ),
        const SizedBox(height: 14),
        TextField(
          onChanged: (v) => setState(() => search = v.toLowerCase().trim()),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, color: Color(0xFF176B52)),
            hintText: 'د محصول نوم ولټوئ...',
            filled: true, fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFE7ECE9))),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFE7ECE9))),
          )),
        const SizedBox(height: 19),
        Row(children: [
          Text('کټګورۍ', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const Spacer(),
          const Text('د خوښې برخه وټاکئ', style: TextStyle(fontSize: 11, color: Colors.black45)),
        ]),
        SizedBox(height: 54, child: FutureBuilder(
          future: categories,
          builder: (context, snap) {
            if (snap.hasError) return const Center(child: Text('کټګورۍ نه لوډېږي'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (snap.data!.isEmpty) return const Center(child: Text('کټګورۍ لا نه دي اضافه شوي'));
            return ListView(scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: const Text('ټول'),
                    selected: selectedCategoryId == null,
                    onSelected: (_) => setState(() => selectedCategoryId = null),
                    selectedColor: const Color(0xFFDDEFE8),
                  ),
                ),
                ...snap.data!.map((category) => Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(categoryName(category)),
                    selected: selectedCategoryId == category['id'].toString(),
                    onSelected: (_) => setState(() =>
                      selectedCategoryId = category['id'].toString()),
                    selectedColor: const Color(0xFFDDEFE8),
                  ),
                )),
              ]);
          },
        )),
        const SizedBox(height: 16),
        Row(children: [Text('محصولات', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)), const Spacer(), const Text('ستاسو لپاره', style: TextStyle(fontSize: 11, color: Colors.black45))]),
        const SizedBox(height: 10),
        FutureBuilder(
          future: products,
          builder: (context, snap) {
            if (snap.hasError) return Text('د محصولاتو لوستل ناکام شول: ${snap.error}');
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!.where((p) =>
              p['name'].toString().toLowerCase().contains(search) &&
              (selectedCategoryId == null ||
                p['category_id']?.toString() == selectedCategoryId)).toList();
            if (list.isEmpty) return Padding(
              padding: const EdgeInsets.all(24),
              child: Text(search.isNotEmpty || selectedCategoryId != null
                ? 'ستاسو د لټون لپاره محصول ونه موندل شو.'
                : 'محصولات لا نه دي اضافه شوي.', textAlign: TextAlign.center));
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: List.generate(2, (column) => Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: column == 0 ? 8 : 0),
                  child: Column(
                    children: [
                      for (var i = column; i < list.length; i += 2)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ProductCard(product: list[i]),
                        ),
                    ],
                  ),
                ),
              )),
            );
          },
        ),
      ]),
    ),
  );
}

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product});
  final Map<String, dynamic> product;

  List<String> get images {
    final rows = product['product_images'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => row['url']?.toString() ?? '')
        .where((url) => url.isNotEmpty).toList();
  }

  void addToCart(BuildContext context) {
    final ok = context.read<CartStore>().add(product);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'ټوکرۍ ته اضافه شو' : 'په یوه Order کې د یوه دوکان محصولات اخیستل کېږي')));
  }

  Widget photo(String url, {int? cacheWidth}) => Image.network(
    url, fit: BoxFit.contain, width: double.infinity, cacheWidth: cacheWidth,
    errorBuilder: (_, __, ___) => const SizedBox(height: 140,
      child: Center(child: Icon(Icons.image_not_supported_outlined))),
    loadingBuilder: (context, child, progress) => progress == null ? child :
      const SizedBox(height: 140, child: Center(child: CircularProgressIndicator())),
  );

  @override
  Widget build(BuildContext context) {
    final photos = images;
    final stock = (product['stock_qty'] as num?)?.toDouble() ?? 0;
    final description = product['description']?.toString().trim() ?? '';
    final name = product['name'].toString();
    final unit = product['unit']?.toString() ?? '';
    return Card(
      margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias,
      color: Colors.white, elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: AppBar(title: Text(name, maxLines: 1)),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              if (photos.isNotEmpty)
                SizedBox(height: 320, child: PageView(
                  children: photos.map((url) => InteractiveViewer(
                    child: photo(url))).toList())),
              if (photos.length > 1)
                Text('${photos.length} عکسونه • د نورو لپاره ښوی کړئ'),
              const SizedBox(height: 16),
              Text(name, style: Theme.of(context).textTheme.titleLarge),
              Text('${product['price']} AFN', style: const TextStyle(
                fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(stock > 0 ? 'موجود: $stock $unit' : 'موجود نه دی'),
              const SizedBox(height: 16),
              const Text('د محصول تفصیل', style: TextStyle(fontWeight: FontWeight.bold)),
              Text(description.isEmpty ? 'تفصیل نه دی ثبت شوی' : description),
              const SizedBox(height: 20),
              FilledButton.icon(onPressed: stock > 0 ? () => addToCart(context) : null,
                icon: const Icon(Icons.add_shopping_cart), label: const Text('ټوکرۍ ته اضافه کړه')),
            ]),
          ))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ColoredBox(color: const Color(0xFFF7F7F7),
            child: photos.isEmpty
              ? const SizedBox(height: 150, child: Icon(Icons.shopping_bag_outlined, size: 48))
              : LayoutBuilder(builder: (context, constraints) => ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 100, maxHeight: 260),
                  child: photo(photos.first, cacheWidth:
                    (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, 1200).toInt()),
                ))),
          Padding(padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              const SizedBox(height: 4),
              Text('${product['price']} AFN', style: const TextStyle(
                color: Color(0xFF176B52), fontSize: 20, fontWeight: FontWeight.w900)),
              if (description.isNotEmpty)
                Text(description, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 4),
              Text(stock > 0 ? 'موجود • $unit' : 'موجود نه دی',
                style: TextStyle(fontSize: 12, color: stock > 0 ? const Color(0xFF176B52) : Colors.black54)),
              Align(alignment: AlignmentDirectional.centerEnd,
                child: IconButton(tooltip: 'ټوکرۍ ته اضافه کړه',
                  onPressed: stock > 0 ? () => addToCart(context) : null,
                  icon: const Icon(Icons.add_shopping_cart))),
            ])),
        ]),
      ),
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
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CheckoutScreen()),
              ),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Checkout / فرمایش ثبت کړه'),
            ),
          ),
        ]))),
      ]);
    }),
  );
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final formKey = GlobalKey<FormState>();
  final label = TextEditingController(text: 'کور');
  final street = TextEditingController();
  final note = TextEditingController();
  late Future<List<Map<String, dynamic>>> zonesFuture;
  String? selectedZoneId;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    zonesFuture = loadZones();
  }

  Future<List<Map<String, dynamic>>> loadZones() async {
    final rows = await supabase
        .from('delivery_zones')
        .select('id,name,province,district,base_fee,per_kg_fee,free_above,min_order')
        .eq('is_active', true)
        .order('province')
        .order('district');
    return List<Map<String, dynamic>>.from(rows);
  }

  Map<String, dynamic>? findZone(List<Map<String, dynamic>> zones) {
    for (final zone in zones) {
      if (zone['id'].toString() == selectedZoneId) return zone;
    }
    return null;
  }

  int estimatedDeliveryFee(Map<String, dynamic> zone, CartStore cart) {
    final weight = cart.items.fold<double>(
      0,
      (sum, item) =>
          sum + ((item['weight_kg'] as num?)?.toDouble() ?? 0) *
              ((item['qty'] as num?)?.toDouble() ?? 0),
    );
    return DeliveryPricing.estimate(
      subtotal: cart.total,
      totalWeightKg: weight,
      baseFee: (zone['base_fee'] as num?)?.toInt() ?? 0,
      perKgFee: (zone['per_kg_fee'] as num?)?.toInt() ?? 0,
      freeAbove: (zone['free_above'] as num?)?.toInt(),
    );
  }

  Future<void> placeOrder(List<Map<String, dynamic>> zones) async {
    final cart = context.read<CartStore>();
    if (cart.items.isEmpty) {
      setState(() => error = 'ټوکرۍ تشه ده.');
      return;
    }
    if (!formKey.currentState!.validate()) return;
    final zone = findZone(zones);
    if (zone == null) {
      setState(() => error = 'د تحویلۍ ساحه انتخاب کړه.');
      return;
    }
    final minimum = (zone['min_order'] as num?)?.toInt() ?? 0;
    if (cart.total < minimum) {
      setState(() => error = 'د دې ساحې لږ تر لږه فرمایش $minimum AFN دی.');
      return;
    }

    setState(() {
      busy = true;
      error = null;
    });
    try {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Login required');
      final address = await supabase
          .from('addresses')
          .insert({
            'user_id': user.id,
            'label': label.text.trim().isEmpty ? null : label.text.trim(),
            'province': zone['province'],
            'district': zone['district'],
            'street': street.text.trim(),
            'zone_id': zone['id'],
          })
          .select('id')
          .single();

      final result = await supabase.rpc('qm_place_order', params: {
        'p_shop_id': cart.items.first['shop_id'].toString(),
        'p_address_id': address['id'].toString(),
        'p_items': cart.items
            .map((item) => {
                  'product_id': item['id'].toString(),
                  'qty': item['qty'],
                })
            .toList(),
        'p_note': note.text.trim().isEmpty ? null : note.text.trim(),
      });
      final rows = List<Map<String, dynamic>>.from(result as List);
      if (rows.isEmpty) throw Exception('Order confirmation was not returned.');
      final order = rows.first;
      cart.clear();

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline,
              color: Color(0xFF176B52), size: 52),
          title: const Text('فرمایش ثبت شو!'),
          content: Text(
            'Order No: ${order['order_no']}\nټولټال: ${order['total']} AFN\nPayment: Cash on Delivery',
            textAlign: TextAlign.center,
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('ښه ده'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    label.dispose();
    street.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartStore>();
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: zonesFuture,
        builder: (context, state) {
          if (state.hasError) {
            return Center(child: Text('Delivery zones لوډ نه شول: ${state.error}'));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final zones = state.data!;
          if (zones.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: const [
                Icon(Icons.local_shipping_outlined,
                    size: 64, color: Colors.orange),
                SizedBox(height: 16),
                Text(
                  'د تحویلۍ ساحې لا نه دي فعالې شوې.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 10),
                Text(
                  'Admin باید لومړی د ولایتونو او ولسوالیو Delivery Zones، فیس او Minimum Order ثبت کړي. تر هغې فرمایش نه شي ثبتېدای.',
                  textAlign: TextAlign.center,
                ),
              ],
            );
          }
          final zone = findZone(zones);
          final minOrder = (zone?['min_order'] as num?)?.toInt() ?? 0;
          final deliveryFee =
              zone == null ? null : estimatedDeliveryFee(zone, cart);
          return Form(
            key: formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('د تحویلۍ معلومات',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedZoneId,
                  decoration: const InputDecoration(labelText: 'ولایت / ولسوالي'),
                  items: zones.map((z) => DropdownMenuItem<String>(
                    value: z['id'].toString(),
                    child: Text('${z['province']} — ${z['district']}'),
                  )).toList(),
                  onChanged: (value) => setState(() {
                    selectedZoneId = value;
                    error = null;
                  }),
                  validator: (v) => v == null ? 'Delivery Zone انتخاب کړه.' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: label,
                  decoration: const InputDecoration(labelText: 'د پتې نوم (اختیاري)'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: street,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'بشپړه پته / کوڅه / کور نمبر',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'بشپړه پته ولیکه.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: note,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'د فرمایش یادونه (اختیاري)',
                  ),
                ),
                if (zone != null) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Delivery: ${zone['name']}',
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text('Minimum Order: $minOrder AFN'),
                          Text('اټکلي Delivery Fee: $deliveryFee AFN'),
                          Text(
                              zone['free_above'] == null
                                  ? 'لومړی کیلو: ${zone['base_fee']} AFN؛ هر اضافي پیل شوی کیلو: ${zone['per_kg_fee']} AFN.'
                                  : 'لومړی کیلو: ${zone['base_fee']} AFN؛ هر اضافي پیل شوی کیلو: ${zone['per_kg_fee']} AFN. د ${zone['free_above']} AFN یا تر هغې د لوړو فرمایشونو لپاره Delivery وړیا ده.',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.black54),
                            ),
                          Text('Subtotal: ${cart.total} AFN'),
                          Text('ټولټال: ${cart.total + (deliveryFee ?? 0)} AFN'),
                          const SizedBox(height: 4),
                          const Text('وروستی فیس به Backend د فرمایش پر مهال حسابوي.',
                              style: TextStyle(fontSize: 11, color: Colors.black54)),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const ListTile(
                  leading: Icon(Icons.payments_outlined),
                  title: Text('Payment Method'),
                  subtitle: Text('Cash on Delivery (COD)'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy || zone == null
                        ? null
                        : () => placeOrder(zones),
                    child: Text(busy ? 'فرمایش ثبتېږي...' : 'فرمایش تایید کړه'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class BuyerOrdersScreen extends StatefulWidget {
  const BuyerOrdersScreen({super.key});

  @override
  State<BuyerOrdersScreen> createState() => _BuyerOrdersScreenState();
}

class _BuyerOrdersScreenState extends State<BuyerOrdersScreen> {
  late Future<List<Map<String, dynamic>>> orders;
  String statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    orders = loadOrders();
  }

  Future<List<Map<String, dynamic>>> loadOrders() async {
    final user = supabase.auth.currentUser;
    if (user == null) return [];
    final rows = await supabase
        .from('orders')
        .select(
          'id,order_no,status,total,subtotal,delivery_fee,placed_at,delivery_province,delivery_district,delivery_street,order_items(product_name,qty,unit_price,line_total),order_status_history!order_status_history_order_id_fkey(status,at,note),payments!payments_order_id_fkey(method,status,amount),deliveries!deliveries_order_id_fkey(status,rider_id,picked_up_at,delivered_at)',
        )
        .eq('buyer_id', user.id)
        .order('placed_at', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> refreshOrders() async {
    final next = loadOrders();
    setState(() => orders = next);
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the request error.
    }
  }

  String statusLabel(String status) => buyerOrderStatusLabel(status);

  Map<String, dynamic>? singleRelation(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first as Map);
    }
    return null;
  }

  Widget trackingInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.black54))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.left,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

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

  Future<void> cancelOrder(Map<String, dynamic> order) async {
    final controller = TextEditingController();
    String? validation;
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('فرمایش لغوه کول'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('د لغوه کولو دلیل ولیکه.'),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                minLines: 2,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'د لغوه کولو دلیل',
                  errorText: validation,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بېرته'),
            ),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isEmpty) {
                  setDialogState(() => validation = 'دلیل ضروري دی.');
                  return;
                }
                Navigator.pop(dialogContext, controller.text.trim());
              },
              child: const Text('لغوه یې کړه'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (reason == null) return;
    try {
      await supabase.rpc('qm_buyer_cancel_order', params: {
        'p_order_id': order['id'].toString(),
        'p_reason': reason,
      });
      if (mounted) {
        refreshOrders();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('فرمایش لغوه شو او Stock بېرته خلاص شو.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فرمایش لغوه نه شو: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('زما فرمایشونه')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: orders,
        builder: (context, state) {
          if (state.hasError) {
            return Center(child: Text('فرمایشونه لوډ نه شول: ${state.error}'));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = state.data!;
          if (rows.isEmpty) {
            return const Center(child: Text('تر اوسه دې فرمایش نه دی ثبت کړی.'));
          }
          final visibleRows = statusFilter == 'all'
              ? rows
              : rows.where((order) => order['status'] == statusFilter).toList();
          return RefreshIndicator(
            onRefresh: refreshOrders,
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
                          orderFilterChip('refunded', 'بېرته ورکړل شوي'),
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
                  (order['order_items'] as List?) ?? [],
                );
                final history = List<Map<String, dynamic>>.from(
                  (order['order_status_history'] as List?) ?? [],
                )..sort((a, b) {
                    final left = DateTime.tryParse(a['at']?.toString() ?? '');
                    final right = DateTime.tryParse(b['at']?.toString() ?? '');
                    if (left == null || right == null) return 0;
                    return left.compareTo(right);
                  });
                final payment = singleRelation(order['payments']);
                final delivery = singleRelation(order['deliveries']);
                final paymentMethod = payment?['method']?.toString() ??
                    'cod';
                final paymentStatus = payment?['status']?.toString() ??
                    'pending';
                final deliveryStatus = delivery?['status']?.toString() ??
                    'assigned';
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ExpansionTile(
                    title: Text('Order ${order['order_no']}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${statusLabel(status)} • ${order['total']} AFN',
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      ...items.map((item) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(item['product_name'].toString()),
                        subtitle: Text('${item['qty']} × ${item['unit_price']} AFN'),
                        trailing: Text('${item['line_total']} AFN'),
                      )),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'پته: ${order['delivery_province']}، ${order['delivery_district']}، ${order['delivery_street']}',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'د پیسو او لېږد معلومات',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            trackingInfoRow(
                              'د ورکړې طریقه',
                              paymentMethod == 'cod'
                                  ? 'نغدي د سپارلو پر مهال (COD)'
                                  : paymentMethod,
                            ),
                            trackingInfoRow(
                              'د پیسو حالت',
                              buyerPaymentStatusLabel(paymentStatus),
                            ),
                            trackingInfoRow(
                              'د لېږد حالت',
                              buyerDeliveryStatusLabel(
                                deliveryStatus,
                                riderAssigned: delivery?['rider_id'] != null,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'د فرمایش د حالت تاریخچه',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 4),
                      if (history.isEmpty)
                        const Text('د تعقیب تاریخچه لا نه ده ثبت شوې.')
                      else
                        ...history.map((entry) {
                          final eventStatus = entry['status']?.toString() ?? '';
                          final note = entry['note']?.toString() ?? '';
                          final timestamp = buyerTrackingTimestamp(entry['at']);
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              eventStatus == status
                                  ? Icons.radio_button_checked
                                  : Icons.check_circle_outline,
                              color: const Color(0xFF087A50),
                            ),
                            title: Text(statusLabel(eventStatus)),
                            subtitle: note.isEmpty ? null : Text(note),
                            trailing: timestamp.isEmpty
                                ? null
                                : Text(
                                    timestamp,
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Colors.black54,
                                    ),
                                  ),
                          );
                        }),
                      const SizedBox(height: 8),
                      if (status == 'placed' || status == 'accepted')
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => cancelOrder(order),
                            icon: const Icon(Icons.cancel_outlined),
                            label: const Text('فرمایش لغوه کړه'),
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

class BuyerNotificationsScreen extends StatefulWidget {
  const BuyerNotificationsScreen({super.key});

  @override
  State<BuyerNotificationsScreen> createState() =>
      _BuyerNotificationsScreenState();
}

class _BuyerNotificationsScreenState extends State<BuyerNotificationsScreen> {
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

  Future<void> refreshNotifications() async {
    final next = loadNotifications();
    setState(() => notifications = next);
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the request error.
    }
  }

  Future<void> markRead(Map<String, dynamic> item) async {
    if (item['is_read'] == true) return;
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('id', item['id'].toString())
          .eq('user_id', supabase.auth.currentUser!.id);
      if (mounted) unawaited(refreshNotifications());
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
      if (mounted) unawaited(refreshNotifications());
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
            onRefresh: refreshNotifications,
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
                      color: const Color(0xFF176B52),
                    ),
                    title: Text(
                      item['title'].toString(),
                      style: TextStyle(
                        fontWeight:
                            read ? FontWeight.normal : FontWeight.bold,
                      ),
                    ),
                    subtitle: Text('${item['body']}\n${item['created_at']}'),
                    isThreeLine: true,
                    trailing: read
                        ? null
                        : const Icon(Icons.circle,
                            color: Color(0xFF176B52), size: 9),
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

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<Map<String, dynamic>?> profile;

  @override
  void initState() {
    super.initState();
    profile = loadProfile();
  }

  Future<Map<String, dynamic>?> loadProfile() async {
    final user = supabase.auth.currentUser;
    if (user == null) return null;
    final row = await supabase
        .from('users')
        .select('id,full_name,phone,language,is_active')
        .eq('id', user.id)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<void> editName(String currentName) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    final controller = TextEditingController(text: currentName);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('خپل نوم بدل کړه'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'بشپړ نوم'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('لغوه'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('ثبت کړه'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final name = value.trim();
    if (name.length < 2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('مهرباني وکړئ صحیح نوم ولیکئ.')),
        );
      }
      return;
    }
    try {
      await supabase.from('users').update({'full_name': name}).eq('id', user.id);
      if (mounted) {
        setState(() => profile = loadProfile());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('نوم په بریالیتوب ثبت شو.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('نوم ثبت نه شو: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = supabase.auth.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('زما حساب')),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: profile,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('حساب لوډ نه شو: ${snap.error}'));
          }
          final data = snap.data;
          final name = data?['full_name']?.toString() ?? '';
          return ListView(padding: const EdgeInsets.all(20), children: [
            const CircleAvatar(radius: 38, child: Icon(Icons.person, size: 38)),
            const SizedBox(height: 12),
            Center(
              child: Text(
                name.isEmpty ? 'QAMVIO کارن' : name,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
            Center(child: Text(data?['phone']?.toString() ?? user?.phone ?? '')),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => editName(name),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('نوم بدل کړه'),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => openQamvioPrivacyPolicy(context),
              icon: const Icon(Icons.privacy_tip_outlined),
              label: const Text('د محرمیت تګلاره'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => requestAccountDeletion(context, 'buyer'),
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              label: const Text(
                'د حساب د حذف غوښتنه',
                style: TextStyle(color: Colors.red),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => signOutWithFeedback(context),
              icon: const Icon(Icons.logout),
              label: const Text('له حسابه وتل'),
            ),
          ]);
        },
      ),
    );
  }
}
