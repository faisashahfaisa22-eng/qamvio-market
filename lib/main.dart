import 'core/purchase.dart';
import 'dart:convert';
import 'dart:math' show Random;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qamvio_ui/operations.dart';
import 'widgets/buyer_controls.dart';
import 'checkout_gps.dart';
import 'package:qamvio_chat/qamvio_chat.dart';
import 'widgets/delivery_tracking_screen.dart';
import 'widgets/market_sections.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, PlatformException;
import 'widgets/photo_viewer.dart';
import 'widgets/shop_panel.dart';
import 'state/catalog.dart';
import 'package:qamvio_ui/qamvio_ui.dart';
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
import 'widgets/buyer_delivery_otp_card.dart';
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
  Widget build(BuildContext context) => MarketFrame(title: 'QAMVIO MARKET',
    updateAppId: 'buyer',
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
        if (state.event == AuthChangeEvent.signedOut) context.read<CartStore>().clear();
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
        : MarketShell(key: ValueKey(supabase.auth.currentUser!.id));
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
    await supabase.auth.signOut(scope: SignOutScope.local);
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
              const Align(alignment: AlignmentDirectional.centerEnd, child: AppearanceButton()),
              const MarketBanner(logo: 'assets/qamvio_market.webp', title: 'QAMVIO MARKET', subtitle: 'خپل بازار، په خپل موبایل کې', icon: Icons.shopping_bag_outlined),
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
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xffffd633),
                    foregroundColor: Colors.black, minimumSize: const Size.fromHeight(50),
                    shape: const StadiumBorder()),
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
                child: Text(message!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
              ),
              if (error != null) Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
              const SizedBox(height: 12),
              const Text(
                'د امنیت لپاره د نوي حساب ایمیل باید تایید شي. د تایید تر بشپړېدو Login نشې کولای.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12),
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
                  Icon(Icons.lock_reset, size: 64, color: Theme.of(context).colorScheme.primary),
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
  final home = GlobalKey<_HomeScreenState>();
  static const cache=FlutterSecureStorage();
  late final CartStore savedBasket;
  late final String cacheKey;
  Future<void> writes=Future.value();
  @override
  void initState(){
    super.initState();
    cacheKey='basket_${supabase.auth.currentUser!.id}';
    savedBasket=context.read<CartStore>();
    savedBasket.addListener(persist);
    restore();
  }
  Future<void> restore() async {
    try{
      final data=await cache.read(key:cacheKey);
      if(!mounted || data==null || savedBasket.count>0 || cacheKey!='basket_${supabase.auth.currentUser?.id}')return;
      savedBasket.restoreOrder(List<Map<String,dynamic>>.from(jsonDecode(data) as List));
    }catch(_){ /* Keep the live basket usable when local storage is unavailable. */ }
  }
  void persist(){
    final data=savedBasket.count==0?null:jsonEncode(savedBasket.items);
    writes=writes.then((_)=>cache.write(key:cacheKey,value:data)).catchError((Object _){});
  }
  @override
  void dispose(){
    savedBasket.removeListener(persist);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final count = context.watch<CartStore>().count;
    final pages = [
      HomeScreen(key: home, account: supabase.auth.currentUser!.id,
        fetchProducts: fetchProducts, fetchCategories: fetchCategories, onCart: () => setState(() => index = 2)),
      CategoriesScreen(onChoose: (id) {
        setState(() => index = 0);
        home.currentState?.selectCategory(id);
      }),
      CartScreen(onBrowse: () => setState(() => index = 0)),
      BuyerOrdersScreen(active: index == 3),
      const ProfileScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(labelBehavior:NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: index,
        onDestinationSelected: (v) {
          FocusScope.of(context).unfocus();
          if (v == 0 && index == 0) {
            home.currentState?.scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
          }
          setState(() => index = v);
        },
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
  const HomeScreen({super.key, required this.account, required this.fetchProducts,
    required this.fetchCategories, this.onCart});
  final VoidCallback? onCart;
  final String account;
  final Future<List<Product>> Function(CatalogQuery, int) fetchProducts;
  final Future<List<Product>> Function() fetchCategories;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

Future<List<Product>> fetchCategories() async => await supabase.from('categories')
    .select('id,name_en,name_ps,name_fa,name_ur,is_active')
    .eq('is_active', true).order('name_en');

Future<List<Product>> fetchProducts(CatalogQuery filters, int offset) =>
    filters.page(offset, (ids, start, end) async {
      Future<List<Product>> request(bool offers) async {
      var q = supabase.from('products')
        .select('id,shop_id,category_id,name,description,unit,price,${offers ? 'regular_price,' : ''}stock_qty,weight_kg,is_listed,updated_at,deleted_at,product_images(url,sort_order)')
        .eq('is_listed', true).isFilter('deleted_at', null);
      if (filters.category != null) q = q.eq('category_id', filters.category!);
      if (filters.available || filters.deals) q = q.gte('stock_qty', 1);
      if (filters.deals) {
        if (!offers) return [];
        q = q.not('regular_price', 'is', null);
      }
      final code = sharedProductId(filters.search);
      if (code != null) {
        q = q.eq('id', code);
      } else if (filters.search.trim().isNotEmpty) {
        q = q.ilike('name', filters.pattern);
      }
      if (ids != null) q = q.inFilter('id', ids);
      final sorted = filters.order == PriceOrder.recent
          ? q.order('updated_at', ascending: false)
          : q.order('price', ascending: filters.order == PriceOrder.low)
              .order('updated_at', ascending: false);
      final rows=await sorted.order('id').range(start,end);
      if(rows.isEmpty)return rows;
      try{
        final shops=await supabase.rpc('qm_purchase',params:{'op':'shops','target':null,'data':{'ids':rows.map((r)=>r['shop_id']).toSet().toList()}});
        for(final row in rows){row['vendor']=shops[row['shop_id']];}
      }catch(_){ /* The item page also loads seller information. */ }
      return rows;
      }
      try {
        return await request(true);
      } on PostgrestException catch (e) {
        if (e.code != '42703' && e.code != 'PGRST204') rethrow;
        return request(false);
      }
    });

Future<List<Map<String, dynamic>>> loadZones() async {
    final rows = await supabase
        .from('delivery_zones')
        .select('id,name,province,district,base_fee,per_kg_fee,free_above,min_order')
        .eq('is_active', true)
        .order('province')
        .order('district');
    return List<Map<String, dynamic>>.from(rows);
  }

class _HomeScreenState extends State<HomeScreen> {
  late final history = SearchHistory(widget.account);
  bool deals = false;
  bool browseAll = false;
  late Future<List<Product>> highlights;

  Future<List<Product>> loadOffers() async {
    try {
      return await widget.fetchProducts(const CatalogQuery(deals: true, available: true), 0);
    } catch (_) {
      return <Product>[];
    }
  }

  void showAreas() {
    final areas = loadZones();
    showModalBottomSheet<void>(context: context, showDragHandle: true,
      builder: (_) => SafeArea(child: Column(children: [
        Text('د رسولو سیمې', style: Theme.of(context).textTheme.titleLarge),
        const Text('وروستی فیس د فرمایش پر مهال ښودل کېږي.'),
        Expanded(child: FutureBuilder<List<Product>>(future: areas, builder: (_, snap) {
          if (snap.hasError) return const Center(child: Text('سیمې پورته نه شوې، بیا هڅه وکړئ.'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.data!.isEmpty) return const Center(child: Text('فعاله سیمه نشته.'));
          return ListView(children: [
            for (final z in snap.data!)
              ListTile(leading: const Icon(Icons.location_on_outlined),
                title: Text([z['province'], z['district'], z['name']].whereType<String>().toSet().join('، ')),
                subtitle: Text("بنسټیز فیس ${z['base_fee']} AFN")),
          ]);
        })),
      ])));
  }

  Future<void> remember() async {
    final value = search.text;
    try {
      await history.remember(sharedProductId(value) == null ? value : 'QM-P-${sharedProductId(value)}');
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لټون په موبایل کې خوندي نه شو.')));
    }
  }

  Future<void> showHistory() async {
    FocusScope.of(context).unfocus();
    try {
      final recent = await history.read();
      if (!mounted) return;
      final term = await showModalBottomSheet<String>(
        context: context, showDragHandle: true, useSafeArea: true,
        builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [
          ListTile(title: const Text('وروستي لټونونه'),
            trailing: recent.isEmpty ? null : TextButton(
              onPressed: () => Navigator.pop(sheet, ''), child: const Text('ټول پاک کړه'))),
          if (recent.isEmpty) const ListTile(title: Text('تر اوسه لټون نه دی ساتل شوی.')),
          for (final entry in recent)
            ListTile(leading: const Icon(Icons.history), title: Text(entry),
              onTap: () => Navigator.pop(sheet, entry)),
        ])),
      );
      if (!mounted || term == null) return;
      if (term.isEmpty) {
        await history.clear();
        return;
      }
      search.text = term;
      onlySaved = deals = available = false;
      category = null;
      remember();
      reload();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('د لټون تاریخچه ونه لوستل شوه.')));
    }
  }

  final search = TextEditingController();
  final scroll = ScrollController();
  late Future<List<Product>> categories;
  late final savedStore = SavedProducts(widget.account);
  Set<String> saved = {};
  bool savedReady = false, saving = false, onlySaved = false, available = false;
  bool loading = false, more = false, failed = false;
  PriceOrder order = PriceOrder.recent;
  String? category;
  List<Product> rows = [];
  int generation = 0, offset = 0;
  Timer? debounce;

  @override
  void initState() {
    super.initState();
    categories = widget.fetchCategories();
    highlights = loadOffers();
    restore();
    reload();
  }

  @override
  void dispose() {
    debounce?.cancel();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> restore() async {
    try {
      final ids = await savedStore.read();
      if (mounted) setState(() { saved = ids; savedReady = true; });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: const Text('د خوښې توکي ونه لوستل شول.'),
          action: SnackBarAction(label: 'بیا هڅه', onPressed: restore)));
    }
  }

  Future<void> toggle(String id) async {
    if (!savedReady || saving) return;
    final next = {...saved};
    if (!next.remove(id)) next.add(id);
    setState(() => saving = true);
    try {
      await savedStore.write(next);
      if (!mounted) return;
      setState(() {
        saved = next;
        if (onlySaved) rows.removeWhere((p) => p['id'] == id);
      });
      if (onlySaved && loading) reload();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('بدلون ونه ساتل شو. بیا هڅه وکړه.')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> reload({bool append = false}) async {
    debounce?.cancel();
    if (!append && scroll.hasClients && scroll.offset > 0) scroll.jumpTo(0);
    final ticket = ++generation;
    final filters = CatalogQuery(search: search.text, category: category, deals: deals,
      available: available, order: order, saved: onlySaved ? saved : null);
    setState(() {
      loading = true;
      failed = false;
      if (!append) { rows = []; offset = 0; more = false; }
    });
    try {
      final data = await widget.fetchProducts(filters, offset);
      if (!mounted || generation != ticket) return;
      setState(() {
        more = !onlySaved && data.length > CatalogQuery.pageSize;
        final page = more ? data.take(CatalogQuery.pageSize) : data;
        offset += page.length;
        final seen = rows.map((p) => p['id']).toSet();
        rows.addAll(page.where((p) => seen.add(p['id'])));
        loading = false;
      });
    } catch (_) {
      if (mounted && generation == ticket) setState(() { loading = false; failed = true; });
    }
  }

  void selectCategory(String? id) {
    browseAll = false;
    search.clear();
    category = id;
    available = onlySaved = deals = false;
    order = PriceOrder.recent;
    if (scroll.hasClients) scroll.jumpTo(0);
    reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: BasketShortcut(open: widget.onCart ?? () => openCart(context)),
    appBar: AppBar(title: const MarketTitle('MARKET', logo: 'assets/qamvio_market.webp'), actions: [
      IconButton(tooltip:'نږدې دوکانونه',icon:const Icon(Icons.near_me_outlined),onPressed:()async{
        try{
          final fix=await CheckoutGps.locate();
          final shops=await marketOps('nearby',null,{'lat':fix.lat,'lng':fix.lng}) as List;
          if(!context.mounted)return;
          await showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(sheet)=>ListView(children:[
            if(shops.isEmpty)const ListTile(title:Text('د ځای معلومات لرونکی دوکان ونه موندل شو.')),
            for(final shop in shops)ListTile(leading:const Icon(Icons.storefront),title:Text(shop['name'].toString()),
              subtitle:Text('${(shop["km"] as num).toStringAsFixed(1)} km • ${shop["available"]==true?"خلاص":"تړلی"}'
                '${shop["prep"]==null?"":" • چمتو کول ${shop["prep"]} دقیقې"}'),
              onTap:()=>Navigator.push(sheet,MaterialPageRoute<void>(builder:(_)=>NearbyCatalog(shop['id'],shop['name'])))),
          ]));
        }catch(_){
          if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('د ځای اجازه او انټرنېټ وګوره.')));
        }
      }),
      const ChatInboxButton(),
      IconButton(tooltip: 'خبرتیاوې', onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const BuyerNotificationsScreen())),
        icon: const Icon(Icons.notifications_none)),
    ], bottom: PreferredSize(preferredSize: const Size.fromHeight(76),
      child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Row(children: [
          Expanded(child: TextField(controller: search, textInputAction: TextInputAction.search,
                onChanged: (_) {
                  if (sharedProductId(search.text) != null) {
                    onlySaved = deals = available = false;
                    category = null;
                  }
                  debounce?.cancel();
                  generation++;
                  setState(() { rows = []; loading = true; failed = more = false; });
                  debounce = Timer(const Duration(milliseconds: 320), () => reload());
                },
                onSubmitted: (_) { remember(); reload(); },
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search),
                  hintText: 'د توکي نوم یا کوډ', filled: true,
                  fillColor: Theme.of(context).colorScheme.surface,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: Theme.of(context).colorScheme.outline)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2)),
                  suffixIcon: search.text.isEmpty ? IconButton(
                    tooltip: 'وروستي لټونونه', icon: const Icon(Icons.history), onPressed: showHistory) : IconButton(
                    tooltip: 'لټون پاک کړه', icon: const Icon(Icons.close),
                    onPressed: () { search.clear(); reload(); })))),
          const SizedBox(width: 8),
          IconButton.filled(tooltip: 'د رسولو سیمې', onPressed: showAreas,
            style: IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.surface,
              foregroundColor: Theme.of(context).colorScheme.primary, minimumSize: const Size.square(50)),
            icon: const Icon(Icons.location_on_outlined)),
        ])))),
    body: RefreshIndicator(
      onRefresh: () async {
        categories = widget.fetchCategories();
        highlights = loadOffers();
        await reload();
      },
      child: CustomScrollView(
        controller: scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 50, child: FutureBuilder<List<Product>>(
                future: categories,
                builder: (context, snap) {
                  if (snap.hasError) return TextButton(onPressed: () =>
                    setState(() => categories = widget.fetchCategories()),
                    child: const Text('کټګورۍ بیا راواخله'));
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final items = [...snap.data!];
                  if (category != null) items.sort((a,b) =>
                    (a['id'] == category ? 0 : 1).compareTo(b['id'] == category ? 0 : 1));
                  return ListView(scrollDirection: Axis.horizontal, children: [
                    ChoiceChip(label: const Text('ټول'), selected: category == null,
                      onSelected: (_) { category = null; reload(); }),
                    for (final c in items)
                      Padding(padding: const EdgeInsetsDirectional.only(start: 8),
                        child: ChoiceChip(label: Text((c['name_ps'] ?? c['name_en']).toString()),
                          selected: category == c['id'],
                          onSelected: (v) { category = v ? c['id'].toString() : null; reload(); })),
                  ]);
                },
              )),
              Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                FilterChip(avatar: const Icon(Icons.check_circle_outline,size:18),label: const Text('یوازې موجود'), selected: available,
                  onSelected: (v) { available = v; reload(); }),
                if(saved.isNotEmpty || onlySaved) FilterChip(avatar: const Icon(Icons.favorite_outline, size: 18),
                  label: Text('زما خوښې (${saved.length})'), selected: onlySaved,
                  onSelected: !savedReady ? null : (v) {
                    if (v) { search.clear(); category = null; available = deals = false; }
                    onlySaved = v; reload();
                  }),
                FilterChip(avatar: const Icon(Icons.local_offer_outlined, size: 18),
                  label: const Text('ځانګړي تخفیفونه'), selected: deals,
                  onSelected: (v) {
                    if (v) { search.clear(); category = null; onlySaved = available = false; }
                    deals = v;
                    reload();
                  }),
              ]),
              if (search.text.isEmpty && category == null && !available && !deals &&
                  !onlySaved && order == PriceOrder.recent && rows.isNotEmpty)
                if (browseAll)
                  TextButton(onPressed: () => setState(() => browseAll = false),
                    child: const Text('بېرته نویو توکو ته'))
                else
                  FutureBuilder<List<Product>>(future: categories, builder: (_, groups) =>
                    FutureBuilder<List<Product>>(future: highlights, builder: (_, offers) =>
                      MarketSections(products: rows, categories: groups.data ?? const [],
                        offers: offers.data ?? const [], openCategory: selectCategory,
                        openProduct: (p) => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => ProductDetailsScreen(product: p))),
                        showAll: () {
                          scroll.jumpTo(0);
                          setState(() => browseAll = true);
                        },
                        showOffers: () {
                          scroll.jumpTo(0);
                          deals = true;
                          reload();
                        }))),
              Row(children: [
                Expanded(child: Text(deals ? 'تخفیفونه' : onlySaved ? 'زما خوښې' : category != null || search.text.isNotEmpty
                  ? 'پایلې' : 'محصولات', style: Theme.of(context).textTheme.titleLarge)),
                if (category != null || search.text.isNotEmpty || deals || onlySaved || available || order != PriceOrder.recent)
                  IconButton(tooltip: 'ټول فلټرونه پاک کړه', icon: const Icon(Icons.filter_alt_off_outlined),
                    onPressed: () => selectCategory(null)),
                PopupMenuButton<PriceOrder>(
                  tooltip: 'ترتیب', initialValue: order,
                  onSelected: (v) { order = v; reload(); },
                  itemBuilder: (_) => [for (final v in PriceOrder.values)
                    PopupMenuItem(value: v, child: Text(v.label))],
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(children: [const Icon(Icons.sort, size: 20),
                      const SizedBox(width: 6), Text(order.label)]))),
              ]),
            ]))),
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid.builder(
              itemCount: rows.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: (MediaQuery.sizeOf(context).width / 160).floor().clamp(1, 5).toInt(),
                mainAxisExtent: 240 + MediaQuery.textScalerOf(context).scale(148),
                crossAxisSpacing: 8, mainAxisSpacing: 6),
              itemBuilder: (_, i) {
                final id = rows[i]['id'].toString();
                return ProductCard(key: ValueKey(id), product: rows[i], onOpen: remember,
                  saved: saved.contains(id), onSave: savedReady ? () => toggle(id) : null);
              })),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(20),
            child: Center(child: loading ? const CircularProgressIndicator()
              : failed || more ? OutlinedButton(
                onPressed: () => reload(append: rows.isNotEmpty),
                child: Text(failed ? 'بیا هڅه وکړه' : 'نور محصولات وګوره'))
              : rows.isNotEmpty ? const SizedBox.shrink() : Column(children: [
                Text(deals && category == null && search.text.isEmpty ? 'اوس مهال تخفیف لرونکي توکي نشته.' : onlySaved && saved.isEmpty ? 'د خوښې توکو د ساتلو لپاره پر زړه ټچ وکړه.'
                  : 'محصول ونه موندل شو.', textAlign: TextAlign.center),
                TextButton(onPressed: () => selectCategory(null), child: const Text('ټول محصولات وګوره')),
              ])))),
        ],
      ),
    ),
  );
}

void openCart(BuildContext context) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const CartScreen()));
}

void addWithFeedback(BuildContext context, Map<String, dynamic> product) {
  final cart = context.read<CartStore>();
  final error = cart.tryAdd(product);
  final count = cart.quantity(product['id'].toString());
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      duration: const Duration(seconds: 2),
      content: Text(error ?? 'ټوکرۍ ته اضافه شو • $count'),
    ));
}

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, this.saved = false, this.onSave, this.onOpen});
  final VoidCallback? onOpen;
  final bool saved;
  final VoidCallback? onSave;
  final Map<String, dynamic> product;

  @override
  Widget build(BuildContext context) {
    void openDetails() {
      onOpen?.call();
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ProductDetailsScreen(product: product),
        ),
      );
    }

    final imgs = product['product_images'];
    final image = imgs is List && imgs.isNotEmpty ? imgs.first['url']?.toString() : null;
    final stock = (product['stock_qty'] as num?)?.toInt() ?? 0;
    return Card(
      margin:const EdgeInsets.symmetric(vertical:4),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: openDetails,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: Stack(fit: StackFit.expand, children: [
            ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: image == null
              ? Icon(Icons.shopping_bag_outlined, size: 48, color: Theme.of(context).colorScheme.primary)
              : Image.network(image, fit: BoxFit.contain, cacheWidth: 480,
                  errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported_outlined))),
            if (onSave != null)
              PositionedDirectional(top: 4, end: 4, child: IconButton.filledTonal(
                tooltip: saved ? 'له خوښو لرې کړه' : 'خوښو ته زیات کړه',
                style: IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.surface),
                onPressed: onSave,
                icon: Icon(saved ? Icons.favorite : Icons.favorite_border,
                  color: saved ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.primary))),
            if (stock > 0 && product['regular_price'] is num && product['regular_price'] > product['price'])
              PositionedDirectional(bottom: 6, start: 6, child: Material(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(12),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text('${(100*(1-product['price']/product['regular_price'])).round()}٪ تخفیف',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onPrimary))))),
            if (stock <= 0)
              PositionedDirectional(bottom: 6, start: 6, child: Material(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text('خلاص شوی', style: TextStyle(fontSize: 12,
                    color: Theme.of(context).colorScheme.onErrorContainer))))),
          ])),
          Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(product['name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700))),
          if(product['vendor']!=null)Padding(padding:const EdgeInsets.symmetric(horizontal:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(product['vendor']['name'],maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
            Text("${product['vendor']['rating']==null?'بې ارزونې':'★ ${product['vendor']['rating']}'}${product['vendor']['eta']==null?'':' · ${product['vendor']['eta']} دقیقې'}",maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
          ])),
          ProductActions(product:product,details:openDetails,add:(){
            final error=context.read<CartStore>().tryAdd(product);
            if(error!=null) {
              ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(SnackBar(content:Text(error)));
            }
          }),
        ]),
      ),
    );
  }
}

class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({super.key, required this.product});
  final Map<String, dynamic> product;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  late final PageController _pageController;
  late final List<Map<String, dynamic>> images;
  int selectedImageIndex = 0;
  late final Future<List<Product>> related = loadRelated();

  Future<List<Product>> loadRelated() async {
    final p = widget.product;
    if (p['is_listed'] != true) return [];
    final category = p['category_id']?.toString();
    final words = titleWords(p).toList()..sort((a,b) => b.length.compareTo(a.length));
    final candidates = <Product>[];
    if (category != null) {
      candidates.addAll(await fetchProducts(CatalogQuery(category: category, available: true), 0));
    }
    if (candidates.length < 5 && words.isNotEmpty) {
      try {
        candidates.addAll(await fetchProducts(CatalogQuery(search: words.first, available: true), 0));
      } catch (_) {
        if (candidates.isEmpty) rethrow;
      }
    }
    return relatedProducts(p, candidates);
  }

  Future<void> shareProduct() async {
    final text = productMessage(widget.product);
    try {
      final result = await SharePlus.instance.share(ShareParams(text: text));
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      // Offer an explicit copy action when no native share target exists.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('د شریکولو مېنو خلاصه نه شوه.'),
      action: SnackBarAction(label: 'کاپي کړه',
        onPressed: () => Clipboard.setData(ClipboardData(text: text)))));
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    final rawImages = widget.product['product_images'];
    images = rawImages is List
        ? rawImages
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .where((item) => item['url'] != null && item['url'].toString().isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    images.sort((a, b) =>
        ((a['sort_order'] as num?)?.toInt() ?? 0)
            .compareTo((b['sort_order'] as num?)?.toInt() ?? 0));
    if (images.length > 6) images.removeRange(6, images.length);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void addToCart() => addWithFeedback(context, widget.product);

  void enlarge(int index) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => PhotoViewer(initial: index, name: widget.product['name'].toString(),
        urls: images.map((image) => image['url'].toString()).toList()),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final name = product['name']?.toString() ?? 'محصول';
    final description = product['description']?.toString().trim() ?? '';
    final price = product['price']?.toString() ?? '0';
    final stock = (product['stock_qty'] as num?)?.toInt() ?? 0;
    final unit = switch (product['unit']?.toString()) {
      'kg' => 'کیلوګرام',
      'carton' => 'کارتن',
      _ => 'عدد',
    };
    final weight = product['weight_kg'];
    final hasWeight = weight is num && weight > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('د محصول تفصیل'),
        actions: [
          IconButton(tooltip: 'محصول شریک کړه', onPressed: shareProduct,
            icon: const Icon(Icons.share_outlined)),
          Consumer<CartStore>(builder: (context, cart, _) => IconButton(
            tooltip: 'ټوکرۍ وګوره', onPressed: () => openCart(context),
            icon: Badge(isLabelVisible: cart.count > 0, label: Text('${cart.count}'),
              child: const Icon(Icons.shopping_cart_outlined)))),
          const AppearanceButton(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: AspectRatio(
              aspectRatio: 1.05,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: images.isEmpty
                    ? Center(
                        child: Icon(Icons.image_outlined,
                            size: 76,
                            color: Theme.of(context).colorScheme.primary),
                      )
                    : PageView.builder(
                        controller: _pageController,
                        itemCount: images.length,
                        onPageChanged: (index) =>
                            setState(() => selectedImageIndex = index),
                        itemBuilder: (context, index) => Stack(fit: StackFit.expand, children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => enlarge(index),
                            child: Image.network(images[index]['url'].toString(),
                              fit: BoxFit.contain, cacheWidth: 1200,
                              errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported_outlined)),
                          ),
                          PositionedDirectional(end: 8, bottom: 8,
                            child: IconButton.filledTonal(
                              tooltip: 'عکس غټ کړه', icon: const Icon(Icons.zoom_in),
                              onPressed: () => enlarge(index))),
                        ]),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (images.isNotEmpty) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'انځور ${selectedImageIndex + 1} / ${images.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, __) => const SizedBox(width: 9),
                itemBuilder: (context, index) {
                  final selected = selectedImageIndex == index;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _pageController.animateToPage(
                      index,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                    ),
                    child: Container(
                      width: 76,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: selected ? 2.5 : 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.network(
                          images[index]['url'].toString(),
                          fit: BoxFit.cover, cacheWidth: 228, cacheHeight: 228,
                          errorBuilder: (_, __, ___) => const Icon(
                              Icons.image_not_supported_outlined),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'د دې محصول نور انځورونه لا نه دي اضافه شوي.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 18),
          Text(name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (product['regular_price'] != null)
                    Text("${product['regular_price']} AFN", textDirection: TextDirection.ltr,
                      style: const TextStyle(decoration: TextDecoration.lineThrough)),
                  Text(
                    '$price AFN',
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.start,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                        avatar: Icon(
                          stock > 0 ? Icons.check_circle_outline : Icons.remove_circle_outline,
                          size: 18,
                        ),
                        label: Text(stock > 0 ? 'موجود: $stock' : 'خلاص شوی'),
                      ),
                      Chip(
                        avatar: const Icon(Icons.inventory_2_outlined, size: 18),
                        label: Text('واحد: $unit'),
                      ),
                      if (hasWeight)
                        Chip(
                          avatar: const Icon(Icons.scale_outlined, size: 18),
                          label: Text('وزن: ${weight.toString()} KG'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (product['shop_id'] != null && product['is_listed'] == true)
            ContactSeller(product: product['id'].toString()),
          if (product['shop_id'] != null && product['is_listed'] == true)
            ShopPanel(shopId: product['shop_id'].toString()),
          const SizedBox(height: 12),
          Text('د محصول تشریح',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                description.isEmpty ? 'د دې محصول تشریح نه ده لیکل شوې.' : description,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
          const ListTile(leading:Icon(Icons.assignment_return_outlined),title:Text('د توکي بېرته سپارل'),subtitle:Text('له سپارلو او تادیې وروسته په فرمایشونو کې د توکي د بیې بېرته غوښتنه ثبتولی شې. غوښتنه د اډمین تر ارزونې وروسته منل یا رد کېږي. د رسولو فیس پکې نشته.')),
          FutureBuilder<List<Product>>(future: related, builder: (context, snap) {
            final items = snap.data;
            if (items == null || items.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 18),
              Text('ورته محصولات', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              SizedBox(height: 246 + MediaQuery.textScalerOf(context).scale(86),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal, itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => SizedBox(width: 178, child: ProductCard(product: items[i])))),
            ]);
          }),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Wrap(alignment:WrapAlignment.spaceEvenly,spacing:6,children:[
          FilledButton.icon(
            onPressed: stock > 0 ? addToCart : null,
            icon: const Icon(Icons.add_shopping_cart_outlined),
            label: Text(stock > 0 ? 'ټوکرۍ ته اضافه کړه' : 'محصول خلاص شوی'),
          ),
          if(stock>0)OutlinedButton(onPressed:(){
            final error=context.read<CartStore>().tryAdd(product);
            if(error==null){openCart(context);}else{ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));}
          },child:const Text('همدا اوس یې وپېره')),
          ]),
        ),
      ),
    );
  }
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key, required this.onChoose});
  final ValueChanged<String> onChoose;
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
          onTap: () => onChoose(c['id'].toString()),
          trailing: const Icon(Icons.chevron_right),
          leading: const Icon(Icons.category_outlined),
          title: Text((c['name_ps'] ?? c['name_fa'] ?? c['name_en']).toString()),
        )).toList());
      },
    ),
  );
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


Future<Map<String,dynamic>> quoteInfo() async {
 final points=await marketOps('points');
 final policy=await supabase.rpc('qm_purchase',params:{'op':'policy','target':null,'data':{}});
 return {'pct':points['اوسنی تخفیف ٪'] as int,'otp':policy['otp'] as bool};
}
Widget bill(CartStore cart,int fee,int pct,{bool detail=false}){
 Widget line(String name,int amount,{bool bold=false})=>Padding(
  padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[
  Expanded(child:Text(name)),Text('$amount AFN',textDirection:TextDirection.ltr,style:TextStyle(fontWeight:bold?FontWeight.bold:FontWeight.normal))]));
 return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 const Text('د فرمایش لنډیز',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),
 if(detail)for(final item in cart.items)line("${item['name']} × ${item['qty']}",(item['price'] as num).toInt()*(item['qty'] as int)),
 line('د توکو بیه',cart.total),line('د رسولو فیس',fee),line('د وفادارۍ تخفیف',-(cart.total*pct~/100)),
 const Divider(),line('ټولې پیسې',payable(cart.total,fee,pct),bold:true)
 ])));
}
class CartQuote extends StatefulWidget{
 const CartQuote({super.key});
 @override State<CartQuote> createState()=>_CartQuoteState();
}
class _CartQuoteState extends State<CartQuote>{
 Future<List<dynamic>> load()async=>Future.wait<dynamic>([loadZones(),quoteInfo()]);
 late Future<List<dynamic>> data=load();
 String? zoneId;
 @override Widget build(BuildContext context){
 final cart=context.watch<CartStore>();
 return FutureBuilder<List<dynamic>>(future:data,builder:(context,snap){
 if(snap.hasError)return TextButton(onPressed:()=>setState(()=>data=load()),child:const Text('د رسولو فیس بیا راواخله'));
 if(!snap.hasData)return const LinearProgressIndicator();
 final zones=snap.data![0] as List<Map<String,dynamic>>;
 if(zones.isEmpty)return const Text('اوس د رسولو سیمه نشته');
 final id=zoneId??(zones.length==1?zones.first['id']:null);
 final zone=id==null?null:zones.firstWhere((z)=>z['id']==id,orElse:()=>{});
 return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 DropdownButtonFormField<String>(isExpanded:true,value:zone==null||zone.isEmpty?null:id,hint:const Text('ولایت او ولسوالي غوره کړه'),
 items:[for(final z in zones)DropdownMenuItem<String>(value:z['id'],child:Text("${z['province']} — ${z['district']}"))],
 onChanged:(v)=>setState(()=>zoneId=v)),
 if(zone!=null&&zone.isNotEmpty)...[
 bill(cart,estimatedDeliveryFee(zone,cart),snap.data![1]['pct']),
 if(cart.total<(zone['min_order']??0))Text("لږ تر لږه فرمایش ${zone['min_order']} AFN دی."),
 FilledButton(onPressed:cart.total<(zone['min_order']??0)?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CheckoutScreen(zoneId:id))),child:const Text('د رسولو پته او تادیه'))
 ]else const Text('د وروستۍ بیې لپاره د رسولو سیمه غوره کړه.')
 ]);
 });
 }
}
class CartScreen extends StatelessWidget {
  const CartScreen({super.key,this.onBrowse});
  final VoidCallback? onBrowse;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('د پېرود ټوکرۍ')),
    body: Consumer<CartStore>(builder: (context, cart, _) {
      if (cart.items.isEmpty) return Center(child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Icon(Icons.shopping_bag_outlined,size:72,color:Theme.of(context).colorScheme.primary),
        const SizedBox(height:16),Text('ټوکرۍ تشه ده',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:16),
        FilledButton.icon(onPressed:onBrowse ?? () => Navigator.of(context).maybePop(),icon:const Icon(Icons.storefront_outlined),label:const Text('بازار ته لاړ شه')),
      ])));
      return Column(children: [
        Expanded(child: ListView(padding: const EdgeInsets.all(12), children: [...cart.items.map((p) {
          final id = p['id'].toString();
          final qty = p['qty'] as int;
          final limit = (p['stock_qty'] as num?)?.floor();
          final full = limit != null && qty >= limit;
          return Card(child: Padding(padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children:[BasketPhoto(p),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(p['name'].toString(), style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text("${p['price']} AFN × $qty", textDirection: TextDirection.ltr),
              ]))]),
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: qty == 1 ? 'لرې کړه' : 'کم کړه',
                      onPressed: () => cart.changeQty(id, -1),
                      icon: Icon(qty == 1 ? Icons.delete_outline : Icons.remove)),
                    Text('$qty'),
                    IconButton(tooltip: 'زیات کړه', onPressed: full ? null : () => cart.changeQty(id, 1),
                      icon: const Icon(Icons.add)),
                  ]),
                  Text("${(p['price'] as num) * qty} AFN", textDirection: TextDirection.ltr,
                    style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
                ]),
              if (limit != null) Text(full ? 'ټول $limit توکي په ټوکرۍ کې دي' : 'په ګودام کې $limit دانې شته، $qty په ټوکرۍ کې دي',
                style: Theme.of(context).textTheme.bodySmall),
            ])));
        }), const CartQuote(),TextButton(onPressed:onBrowse??()=>Navigator.maybePop(context),child:const Text('بېرته پېرود ته لاړ شه'))])),
      ]);
    }),
  );
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key,this.zoneId}); final String? zoneId;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final formKey = GlobalKey<FormState>();
  final label = TextEditingController(text: 'کور');
  final street = TextEditingController();
  final note = TextEditingController();
  late Future<List<Map<String, dynamic>>> zonesFuture;
  bool locating = false;
  String? gpsIssue;

  final phone=TextEditingController();
  final recipient=TextEditingController();
  final code=TextEditingController();
  bool sending=false,otp=false,consent=false;
  String sent='',confirmed='';
  int pct=0;
  Future<List<Map<String,dynamic>>> loadCheckout()async{
    final info=await quoteInfo();
    pct=info['pct'];otp=info['otp'];
    if(!mounted)return [];
    final u=supabase.auth.currentUser;
    if(u?.phoneConfirmedAt!=null)confirmed=afghanPhone(u?.phone??'');
    if(phone.text.isEmpty)phone.text=confirmed;
    return loadZones();
  }
  Future<void> verifyNumber()async{
    final n=afghanPhone(phone.text);
    if(n.isEmpty||sending)return;
    setState((){sending=true;error=null;});
    try{
      if(sent!=n){
        await supabase.auth.updateUser(UserAttributes(phone:n));
        sent=n;
      }else{
        await supabase.auth.verifyOTP(type:OtpType.phoneChange,phone:n,token:code.text.trim());
        final u=(await supabase.auth.getUser()).user;
        if(u?.phoneConfirmedAt!=null && afghanPhone(u?.phone??'')==n)confirmed=n;
      }
    }catch(_){error='شمېره تایید نه شوه. کوډ او د پیغام خدمت وګوره.';}
    finally{if(mounted)setState(()=>sending=false);}
  }
  Future<bool> checkVpn() async {
    if (!await CheckoutGps.vpn()) return mounted;
    if (!mounted) return false;
    final useGps = await showDialog<bool>(
      context: context, builder: (ctx) => AlertDialog(
        title: const Text('VPN فعال دی'),
        content: const Text('د سپارلو ځای د موبایل له موقعیت څخه اخیستل کېږي. که VPN بندول غواړئ، تنظیمات خلاص کړئ او بیا فرمایش تایید کړئ.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('د VPN تنظیمات')),
          FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('په اوسني موقعیت دوام ورکړئ')),
        ],
      ));
    if (useGps == false && mounted) await CheckoutGps.settings('vpn');
    return useGps == true;
  }
  String? selectedZoneId;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    selectedZoneId=widget.zoneId;
    zonesFuture=loadCheckout();
  }

  Map<String, dynamic>? findZone(List<Map<String, dynamic>> zones) {
    for (final zone in zones) {
      if (zone['id'].toString() == selectedZoneId) return zone;
    }
    return null;
  }

  Future<void> placeOrder(List<Map<String, dynamic>> zones) async {
    if (busy) return;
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
      if (!await checkVpn() || !mounted) return;
      setState(() { locating = true; gpsIssue = null; });
      late final CheckoutFix dropoff;
      try {
        dropoff = await CheckoutGps.locate();
      } on PlatformException catch (e) {
        if (mounted) setState(() {
          gpsIssue = e.code;
          error = CheckoutGps.message(e.code);
        });
        return;
      } finally {
        if (mounted) setState(() => locating = false);
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true ||
          supabase.auth.currentUser?.id != user.id || cart.items.isEmpty) return;
      const storage=FlutterSecureStorage();
      final key='pending_checkout_${user.id}';
      final items=cart.items.map((item)=><String,dynamic>{
        'product_id':item['id'].toString(),'qty':item['qty'],'expected_price':item['price']
      }).toList()..sort((a,b)=>a['product_id'].toString().compareTo(b['product_id'].toString()));
      final shop=cart.items.first['shop_id'].toString();
      final streetText=street.text.trim(), labelText=label.text.trim(), message=note.text.trim();
      final total=payable(cart.total,estimatedDeliveryFee(zone,cart),pct);
      final number=afghanPhone(phone.text);
      final intent=jsonEncode([shop,items,zone['id'],streetText,labelText,message,number,recipient.text.trim(),total]);
      final raw=await storage.read(key:key);
      final pending=raw==null?null:jsonDecode(raw) as Map<String,dynamic>;
      if(pending!=null && pending['intent']!=intent){
        final prior=await marketOps('receipt',pending['token'] as String);
        await storage.delete(key:key);
        if(mounted) setState(()=>error=prior['order_no']==null
          ? 'ټوکرۍ بدله شوې. معلومات بیا وګوره او تایید یې کړه.'
          : 'پخوانی فرمایش ${prior["order_no"]} ثبت شوی. د نوي فرمایش توکي بیا وګوره.');
        return;
      }
      late final Map<String,dynamic> request;
      if(pending!=null){
        request=Map<String,dynamic>.from(pending['request'] as Map);
      }else{
        final address=await supabase.from('addresses').insert({
          'user_id':user.id,'label':labelText.isEmpty?null:labelText,'province':zone['province'],
          'district':zone['district'],'street':streetText,'lat':dropoff.lat,'lng':dropoff.lng,'zone_id':zone['id'],
        }).select('id').single();
        final random=Random.secure();
        final token=List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
        request={'token':token,'phone':number,'recipient':recipient.text.trim(),'total':total,'items':items,'address':address['id'],'note':message.isEmpty?null:message};
        await storage.write(key:key,value:jsonEncode({'intent':intent,'token':token,'request':request}));
      }
      if(!mounted || supabase.auth.currentUser?.id!=user.id)return;
      final order=await supabase.rpc('qm_purchase',params:{'op':'checkout','target':shop,'data':request}).timeout(const Duration(seconds:25));
      if(supabase.auth.currentUser?.id!=user.id)return;
      await storage.delete(key:key);
      if(supabase.auth.currentUser?.id!=user.id)return;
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
            'د فرمایش شمېره: ${order['order_no']}\nتخفیف: ${order['discount']??0} AFN\nټولټال: ${order['total']} AFN\nتادیه د سپارلو پر وخت',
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
      if(e is PostgrestException && ['Quote changed','Verify phone'].contains(e.message)){
        if(mounted)setState((){error='بیه یا د تصدیق شرط بدل شو. معلومات بیا وګوره.';zonesFuture=loadCheckout();});
        return;
      }
      if (mounted) setState(() => error = e is PostgrestException && e.message == 'Price changed'
        ? 'بیه بدله شوې ده. فرمایش ثبت نه شو. لېست تازه او توکي بیا ټوکرۍ ته زیات کړه.' : e is PostgrestException && e.message=='Shop closed' ? 'دوکان اوس تړلی دی.' : 'تایید ترلاسه نه شو. خپل فرمایشونه وګوره او هماغه غوښتنه بیا وازمویه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    phone.dispose();recipient.dispose();code.dispose();
    if (locating) unawaited(CheckoutGps.cancel());
    label.dispose();
    street.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartStore>();
    return PopScope(canPop:!busy,child:Scaffold(
      appBar: AppBar(title: const Text('فرمایش تایید کړه')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: zonesFuture,
        builder: (context, state) {
          if (state.hasError) {
            return Center(child:TextButton(onPressed:()=>setState(()=>zonesFuture=loadCheckout()),child:const Text('د رسولو سیمې بیا راواخله')));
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
                  'د رسولو سیمې لا نه دي ثبت شوې. وروسته بیا هڅه وکړه.',
                  textAlign: TextAlign.center,
                ),
              ],
            );
          }
          final zone = findZone(zones);
          final number=afghanPhone(phone.text);
          final minOrder = (zone?['min_order'] as num?)?.toInt() ?? 0;
          final deliveryFee =
              zone == null ? null : estimatedDeliveryFee(zone, cart);
          final missing=zone==null?'ولایت او ولسوالي غوره کړه':recipient.text.trim().length<2?'بشپړ نوم ولیکه':number.isEmpty?'سمه موبایل شمېره ولیکه':otp&&confirmed!=number?'شمېره تایید کړه':street.text.trim().isEmpty?'بشپړه پته ولیکه':cart.total<minOrder?'لږ تر لږه فرمایش $minOrder AFN دی':!consent?'د اړیکې اجازه تایید کړه':null;
          return Form(
            key: formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('د تحویلۍ معلومات',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded:true,
                  hint:const Text('ولایت غوره کړه'),
                  value: zone==null?null:selectedZoneId,
                  decoration: const InputDecoration(labelText: 'ولایت / ولسوالي',floatingLabelBehavior:FloatingLabelBehavior.always),
                  items: zones.map((z) => DropdownMenuItem<String>(
                    value: z['id'].toString(),
                    child: Text('${z['province']} — ${z['district']}'),
                  )).toList(),
                  onChanged: busy ? null : (value) => setState(() {
                    selectedZoneId = value;
                    error = null;
                  }),
                  validator: (v) => v == null ? 'د رسولو سیمه غوره کړه.' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller:recipient,enabled:!busy,maxLength:80,onChanged:(_)=>setState((){}),
                  decoration:const InputDecoration(labelText:'بشپړ نوم',counterText:'')),
                const SizedBox(height:12),
                TextFormField(controller:phone,enabled:!busy&&!sending,textDirection:TextDirection.ltr,keyboardType:TextInputType.phone,
                  onChanged:(_)=>setState((){sent='';code.clear();consent=false;}),
                  decoration:const InputDecoration(labelText:'د موبایل شمېره',hintText:'07XX XXX XXX')),
                if(otp && (confirmed!=number || number.isEmpty))...[
                  const Text('د کوډ په غوښتلو سره به دا شمېره د حساب د ننوتلو لپاره هم ثبت شي. یوازې خپله شمېره وکاروه.'),
                  if(sent.isNotEmpty)TextField(controller:code,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'د پیغام کوډ')),
                  OutlinedButton(onPressed:number.isEmpty||sending||busy?null:verifyNumber,child:Text(sent.isEmpty?'د تایید کوډ وغواړه':'کوډ تایید کړه')),
                  if(sent.isNotEmpty)TextButton(onPressed:sending||busy?null:()=>setState((){sent='';code.clear();}),child:const Text('بیا کوډ غوښتل'))
                ],
                const SizedBox(height:12),
                TextFormField(
                  controller: label,
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: 'د پتې نوم (اختیاري)'),
                ),
                const SizedBox(height: 12),
                const Card(child: ListTile(
                  leading: Icon(Icons.gps_fixed),
                  title: Text('د سپارلو ځای • اوسنی موقعیت'),
                  subtitle: Text('په تایید سره به د موبایل دقیق ځای یو ځل د سپارلو لپاره ثبت شي. فرمایش د سپارلو له ځایه وکړئ.'),
                )),
                TextFormField(
                  controller: street,onChanged:(_)=>setState((){}),
                  enabled: !busy,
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
                  enabled: !busy,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'د فرمایش یادونه (اختیاري)',
                  ),
                ),
                if(deliveryFee!=null)bill(cart,deliveryFee,pct,detail:true),
                const ListTile(leading:Icon(Icons.payments_outlined),title:Text('د تادیې طریقه'),subtitle:Text('د سپارلو پر وخت نغدي تادیه (COD)')),
                CheckboxListTile(value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v??false),
                  title:const Text('اجازه ورکوم چې د دې فرمایش د رسولو لپاره زما نوم او شمېره له پلورونکي، ټاکل شوي رایډر او مسؤول اډمین سره شریک شي.')),
                if(missing!=null)Text(missing,style:TextStyle(color:Theme.of(context).colorScheme.error)),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
                const SizedBox(height: 12),
                if (!busy && (gpsIssue == 'permission' || gpsIssue == 'disabled'))
                  TextButton.icon(
                    onPressed: () => CheckoutGps.settings(gpsIssue!),
                    icon: const Icon(Icons.settings), label: const Text('تنظیمات خلاص کړئ')),
                if (locating) ...[
                  const LinearProgressIndicator(),
                  TextButton(onPressed: CheckoutGps.cancel, child: const Text('د موقعیت لټون بند کړئ')),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy || sending || missing!=null || cart.items.isEmpty
                        ? null
                        : () => placeOrder(zones),
                    child: Text(locating ? 'دقیق موقعیت لټول کېږي...' : busy ? 'فرمایش ثبتېږي...' : 'فرمایش تایید کړه'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ));
  }
}

class BuyerOrdersScreen extends StatefulWidget {
  const BuyerOrdersScreen({super.key, this.active = true, this.loader});
  final Future<List<Map<String, dynamic>>> Function()? loader;
  final bool active;

  @override
  State<BuyerOrdersScreen> createState() => _BuyerOrdersScreenState();
}

class _BuyerOrdersScreenState extends State<BuyerOrdersScreen> {
  late Future<List<Map<String, dynamic>>> orders;
  String statusFilter = 'all';

  final signals=OrderSignals();
  Future<void> reorder(List<Map<String,dynamic>> items) async {
    final basket=context.read<CartStore>();
    try{
      if(basket.count!=0 || items.isEmpty)throw const FormatException();
      final ids=items.map((e)=>e['product_id'] as String).toList();
      final rows=await supabase.from('products').select('*,product_images(url,sort_order)')
        .inFilter('id',ids).eq('is_listed',true).isFilter('deleted_at',null);
      final copy=<Map<String,dynamic>>[];
      for(final item in items){
        final product=rows.singleWhere((p)=>p['id']==item['product_id']);
        final qty=item['qty'] as num;
        if(qty<=0 || qty!=qty.toInt() || qty>(product['stock_qty'] as num))throw const FormatException();
        copy.add({...product,'qty':qty.toInt()});
      }
      if(!mounted || basket.count!=0)return;
      basket.restoreOrder(copy);
      openCart(context);
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        basket.count>0?'لومړی اوسنۍ ټوکرۍ تشه کړه.':'ټول توکي په پخواني مقدار ترلاسه نه شول.')));
    }
  }
  final reviewed = <String>{};
  Timer? timer;
  bool checking = false;
  bool stale = false;

  @override
  void initState() {
    super.initState();
    orders = loadOrders();
    if(widget.loader==null) signals.listen('buyer',refreshOrders);
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (widget.active && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) refreshOrders();
    });
  }

  @override
  void didUpdateWidget(BuyerOrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) refreshOrders();
  }

  @override
  void dispose() {
    signals.dispose();
    timer?.cancel();
    super.dispose();
  }

  Future<void> review(String id) async {
    final result = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => ReviewDialog(submit: (score, comment) async {
        await supabase.rpc('qm_buyer_submit_review', params: {
          'p_order_id': id, 'p_rating': score, 'p_comment': comment,
        });
      }));
    if (!mounted || result == null) return;
    setState(() => reviewed.add(id));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
      result ? 'ستاسې نظر ثبت شو.' : 'مخکې مو دې فرمایش ته نظر ورکړی دی.')));
  }

  Future<List<Map<String, dynamic>>> loadOrders() async {
    if (widget.loader != null) return widget.loader!();
    final user = supabase.auth.currentUser;
    if (user == null) return [];
    final rows = await supabase
        .from('orders')
        .select(
          'id,order_no,status,total,subtotal,discount,delivery_fee,placed_at,delivery_province,delivery_district,delivery_street,delivery_lat,delivery_lng,order_items(product_id,product_name,qty,unit_price,line_total),order_status_history!order_status_history_order_id_fkey(status,at),payments!payments_order_id_fkey(method,status,amount),deliveries!deliveries_order_id_fkey(id,status,picked_up_at,delivered_at)',
        )
        .eq('buyer_id', user.id)
        .order('placed_at', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> refreshOrders() async {
    if (checking) return;
    checking = true;
    try {
      final next = await loadOrders().timeout(const Duration(seconds: 15));
      if (mounted) setState(() { orders = Future.value(next); stale = false; });
    } catch (_) {
      if (mounted) setState(() => stale = true);
    } finally {
      checking = false;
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
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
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

  Future<void> requestReturn(Map<String,dynamic> order)async{
    final max=(order['subtotal'] as num).toInt()-((order['discount']??0) as num).toInt();
    var reason='',amount='$max';
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('د توکي او پیسو بېرته سپارل'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('د توکو تر $max AFN پورې غوښتنه د اډمین له ارزونې وروسته منل یا رد کېږي. د رسولو فیس پکې نشته.'),
        TextFormField(initialValue:amount,keyboardType:TextInputType.number,onChanged:(v)=>refresh(()=>amount=v),decoration:const InputDecoration(labelText:'مبلغ په افغانیو')),
        TextField(maxLength:400,onChanged:(v)=>refresh(()=>reason=v.trim()),decoration:const InputDecoration(labelText:'د توکي نوم او دلیل')),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('لغوه')),
      FilledButton(onPressed:reason.isEmpty||(int.tryParse(amount)??0)<=0||int.parse(amount)>max?null:()=>Navigator.pop(ctx,true),child:const Text('غوښتنه ثبت کړه'))])));
    if(yes!=true||!mounted)return;
    var message='غوښتنه د ارزونې لپاره ثبت شوه.';
    try{await supabase.rpc('qm_buyer_request_refund',params:{'p_order_id':order['id'],'p_amount':int.parse(amount),'p_reason':reason});}
    catch(_){message='غوښتنه تایید نه شوه. مبلغ او پخوانۍ غوښتنې وګوره.';}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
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
      appBar: AppBar(title: const Text('زما فرمایشونه'), actions: [
        if (stale) const Tooltip(message: 'تازه معلومات نه دي ترلاسه شوي', child: Icon(Icons.cloud_off)),
        IconButton(onPressed: refreshOrders, tooltip: 'تازه کړه', icon: const Icon(Icons.refresh)),
      ]),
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
                    key: PageStorageKey(order['id']),
                    title: Text('فرمایش ${order['order_no']}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${statusLabel(status)} • ${order['total']} AFN',
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Wrap(children:[
                        OutlinedButton.icon(onPressed:()=>reorder(items),icon:const Icon(Icons.replay),label:const Text('په اوسنۍ بیه بیا اخیستل')),
                        TextButton(onPressed:()=>reportProblem(context,order['id']),child:const Text('شکایت')),
                      ]),
                      if (status == 'delivered')
                        OutlinedButton.icon(
                          onPressed: reviewed.contains(order['id']) ? null : () => review(order['id'].toString()),
                          icon: const Icon(Icons.star_outline),
                          label: Text(reviewed.contains(order['id']) ? 'نظر ثبت شوی' : 'دوکان ته ستوري ورکړه')),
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
                              deliveryStatus == 'assigned'
                                  ? 'د فرمایش اخیستلو ته انتظار'
                                  : buyerDeliveryStatusLabel(deliveryStatus),
                            ),
                          ],
                        ),
                      ),
                      if (delivery != null &&
                          deliveryStatus == 'picked_up' &&
                          delivery['id'] != null) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.map_outlined),
                          label: const Text('د رایډر موقعیت وګوره'),
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => DeliveryTrackingScreen(
                              deliveryId: delivery['id'].toString(),
                              destinationLat: double.tryParse(order['delivery_lat'].toString()),
                              destinationLng: double.tryParse(order['delivery_lng'].toString()),
                            ))),
                        ),
                        BuyerDeliveryOtpCard(
                          key: ValueKey(delivery['id']),
                          deliveryId: delivery['id'].toString(),
                          deliveryStatus: deliveryStatus,
                        ),
                      ],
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
                          final timestamp = buyerTrackingTimestamp(entry['at']);
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              eventStatus == status
                                  ? Icons.radio_button_checked
                                  : Icons.check_circle_outline,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            title: Text(statusLabel(eventStatus)),
                            trailing: timestamp.isEmpty
                                ? null
                                : Text(
                                    timestamp,
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(
                                      fontSize: 10,

                                    ),
                                  ),
                          );
                        }),
                      const SizedBox(height: 8),
                      if(status=='delivered'||status=='refunded')TextButton(onPressed:()async{
                        try{
                          final rows=await supabase.rpc('qm_purchase',params:{'op':'returns','target':order['id'],'data':{}}) as List;
                          if(!context.mounted)return;
                          const names={'requested':'د ارزونې په تمه','approved':'منل شوې','rejected':'رد شوې','processed':'ورکړل شوې'};
                          await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('د بېرته ورکړې غوښتنې'),content:SingleChildScrollView(child:Text(rows.isEmpty?'غوښتنه نشته':rows.map((r)=>"${r['amount']} AFN · ${names[r['status']]??'د ارزونې لاندې'}").join('\n'))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('بندول'))]));
                        }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('غوښتنې ترلاسه نه شوې')));}
                      },child:const Text('د بېرته ورکړې حالت')),
                      if(status=='delivered'&&paymentStatus=='paid')OutlinedButton.icon(onPressed:()=>requestReturn(order),icon:const Icon(Icons.assignment_return_outlined),label:const Text('د توکي او پیسو بېرته سپارل')),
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
                  color: read ? null : Theme.of(context).colorScheme.primaryContainer,
                  child: ListTile(
                    onTap: () => markRead(item),
                    leading: Icon(
                      read
                          ? Icons.notifications_none
                          : Icons.notifications_active,
                      color: Theme.of(context).colorScheme.primary,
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
      appBar: AppBar(title: const Text('زما حساب'), actions: const [AppearanceButton()]),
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
            const OperationsCard('points','هر بشپړ فرمایش یو امتیاز لري'),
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
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('د QAMVIO په اړه', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 8),
                    Text('د مرستې لپاره Email وکاروئ. د مشتری او دوکاندار چیټ د اپلیکیشن دننه دی.'),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.email_outlined),
                      title: Text('Email'),
                      subtitle: SelectableText('faisalsafi273@gmail.com'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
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

class NearbyCatalog extends StatefulWidget {
  const NearbyCatalog(this.id,this.name,{super.key});
  final String id,name;
  @override
  State<NearbyCatalog> createState()=>_NearbyState();
}
class _NearbyState extends State<NearbyCatalog>{
  late final products=supabase.from('products').select('*,product_images(url,sort_order)')
    .eq('shop_id',widget.id).eq('is_listed',true).isFilter('deleted_at',null).gte('stock_qty',1).order('updated_at',ascending:false);
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.name)),
    body:FutureBuilder<List<Map<String,dynamic>>>(future:products,builder:(_,snap){
      if(snap.hasError)return const Center(child:Text('معلومات ترلاسه نه شول'));
      if(!snap.hasData)return const Center(child:CircularProgressIndicator());
      final rows=snap.data!;
      if(rows.isEmpty)return const Center(child:Text('اوس توکي نشته'));
      return ListView.builder(itemCount:rows.length,itemBuilder:(_,i)=>ListTile(
        title:Text(rows[i]['name'].toString()),trailing:Text('${rows[i]["price"]} AFN'),
        onTap:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>ProductDetailsScreen(product:rows[i])))));
    }));
}
