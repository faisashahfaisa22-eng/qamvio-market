import 'package:qamvio_ui/operations.dart';
import 'package:flutter/services.dart' show SystemSound,SystemSoundType,HapticFeedback;
import 'package:qamvio_chat/qamvio_chat.dart';
import 'package:qamvio_ui/qamvio_ui.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/app_config.dart';
import 'package:qamvio_core/auth_error_message.dart';
import 'core/secure_auth_storage.dart';
import 'package:qamvio_core/password_policy.dart';
import 'features/wallet/wallet_snapshot.dart';
import 'features/market_directory.dart';
import 'core/order_workflow.dart';
import 'core/seller_push_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SellerPushNotifications.initializeFirebase();
  try {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabasePublishableKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureAuthStorage(),
      ),
    );
    runApp(const QamvioSellerApp());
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
                'QAMVIO SELLER له سرور سره وصل نه شو. انټرنېټ وګوره او اپلیکیشن بیا خلاص کړه.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
const brandGreen = Color(0xFF087A50);


class QamvioSellerApp extends StatelessWidget {
  const QamvioSellerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MarketFrame(
      title: 'QAMVIO SELLER',
      updateAppId: 'seller',
      scaffoldMessengerKey: SellerPushNotifications.scaffoldMessengerKey,
      home: const AuthGate(),
    );
  }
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
    if (_passwordRecoveryActive) return const SellerPasswordRecoveryScreen();
    if (_authStreamUnavailable && supabase.auth.currentSession == null) {
      return AuthConnectionErrorScreen(onContinue: _continueToLogin);
    }
    return supabase.auth.currentSession == null
        ? const SellerAuthScreen()
        : SellerAccessGate(key: ValueKey(supabase.auth.currentUser?.id));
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
    await SellerPushNotifications.unregister(supabase);
    await supabase.auth.signOut(scope: SignOutScope.local);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('له حسابه وتل بشپړ نه شول. بیا هڅه وکړه.')),
      );
    }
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
        if (!mounted) return;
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
      if (mounted) setState(() => error = authErrorMessage(e.message));
    } catch (_) {
      if (mounted) setState(() => error = 'اوس مهال غوښتنه بشپړه نه شوه. بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> sendPasswordReset() async {
    final address = email.text.trim().toLowerCase();
    if (address.isEmpty ||
        !RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(address)) {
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
                    const Align(alignment: AlignmentDirectional.centerEnd, child: AppearanceButton()),
                    const MarketBanner(logo: 'assets/qamvio_seller.webp', title: 'QAMVIO SELLER', subtitle: 'د خپل دوکان مدیریت په یوه ځای کې', icon: Icons.storefront_rounded),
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
                          style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 18),
                    const Text(
                      'د Seller حساب فعالولو لپاره ایمیل باید تایید شي. د دوکان جوړولو غوښتنه به د QAMVIO له خوا وکتل شي.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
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
  bool passwordUpdated = false;
  String? error;

  Future<void> returnToLogin() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await SellerPushNotifications.unregister(supabase);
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
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await supabase.auth.updateUser(
        UserAttributes(password: password.text),
      );
      if (!mounted) return;
      setState(() {
        passwordUpdated = true;
        error = null;
      });
      try {
        await SellerPushNotifications.unregister(supabase);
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
}

class _SellerAccessData {
  const _SellerAccessData({required this.isAdmin, required this.shops});

  final bool isAdmin;
  final List<Map<String, dynamic>> shops;
}

class SellerAccessGate extends StatefulWidget {
  const SellerAccessGate({super.key});

  @override
  State<SellerAccessGate> createState() => _SellerAccessGateState();
}

class _SellerAccessGateState extends State<SellerAccessGate> {
  late Future<_SellerAccessData> accessFuture;

  @override
  void initState() {
    super.initState();
    accessFuture = loadAccess();
  }

  Future<_SellerAccessData> loadAccess() async {
    final user = supabase.auth.currentUser;
    if (user == null) throw Exception('Login required');

    // Check the signed-in user's own role first. Admins must not be sent
    // through seller onboarding or be assigned a seller role automatically.
    // Use the SECURITY DEFINER RPC so admin detection does not depend
    // on direct table visibility or client-side RLS behavior.
    final isAdmin = await supabase.rpc('qm_is_admin') == true;
    if (isAdmin) {
      return const _SellerAccessData(isAdmin: true, shops: []);
    }

    await supabase.rpc('qm_request_seller_role');
    final result = await supabase.rpc('qm_my_shops');
    return _SellerAccessData(
      isAdmin: false,
      shops: List<Map<String, dynamic>>.from(result as List),
    );
  }

  void reload() {
    setState(() => accessFuture = loadAccess());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_SellerAccessData>(
      future: accessFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LoadingScreen(message: 'حساب چمتو کېږي...');
        }
        if (snapshot.hasError) {
          return ErrorScreen(
            message: snapshot.error.toString(),
            onRetry: reload,
          );
        }
        final access = snapshot.data!;
        if (access.isAdmin) {
          return Scaffold(
            appBar: AppBar(title: const MarketTitle('SELLER', logo: 'assets/qamvio_seller.webp')),
            body: Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.admin_panel_settings_outlined, size: 56),
                const SizedBox(height: 16),
                const Text('د ادارې لپاره QAMVIO ADMIN خلاص کړه. دلته د پلورونکي حساب وکاروه.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 20),
                FilledButton(onPressed: () => signOutWithFeedback(context),
                    child: const Text('له حسابه ووځه')),
              ]),
            )),
          );
        }
        final shops = access.shops;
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
            style: TextStyle(fontSize: 13),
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
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 20),
              FilledButton.tonal(
                onPressed: onRefresh,
                child: const Text('بیا وګوره'),
              ),
              TextButton(
                onPressed: () => signOutWithFeedback(context),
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
              const Text('دا دوکان فعال نه دی. د معلوماتو لپاره له ملاتړ سره اړیکه ونیسئ.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(shop['name']?.toString() ?? ''),
              const SizedBox(height: 18),
              OutlinedButton(
                  onPressed: onRefresh, child: const Text('بیا وګوره')),
              TextButton(
                onPressed: () => signOutWithFeedback(context),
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
  void initState() {
    super.initState();
    unawaited(
      SellerPushNotifications.registerForSeller(
        supabase: supabase,
        shopId: widget.shop['id'].toString(),
      ),
    );
  }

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
      bottomNavigationBar: NavigationBar(labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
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
    final report=await marketOps('summary',shopId) as Map;
    return report.map<String,int>((k,v)=>MapEntry(k.toString(),(v as num).toInt()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const MarketTitle('SELLER', logo: 'assets/qamvio_seller.webp'),
        actions: const [ChatInboxButton(seller: true), AppearanceButton()],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final next = loadSummary();
          setState(() => summary = next);
          try {
            await next;
          } catch (_) {
            // FutureBuilder displays the request error.
          }
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            OperationsCard('profit','د دوکان نننۍ ګټه',target:widget.shop['id'].toString()),
            OperationsCard('seller','د پلور او موجودۍ راپور',target:widget.shop['id'].toString()),
            OutlinedButton.icon(icon:const Icon(Icons.schedule),label:const Text('د رسولو اټکلی وخت وټاکه'),onPressed:()async{
              int? value;
              final minutes=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
               title:const Text('تر پېرودونکي پورې ټول وخت'),
               content:TextField(keyboardType:TextInputType.number,onChanged:(v)=>update(()=>value=int.tryParse(v)),decoration:const InputDecoration(labelText:'دقیقې، له ۱ تر ۴۳۲۰۰')),
               actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('لغوه')),
                 FilledButton(onPressed:(value??0)<1||value!>43200?null:()=>Navigator.pop(ctx,value),child:const Text('ثبت'))])));
              if(minutes==null||!mounted)return;
              var result='اټکلی وخت ثبت شو.';
              try{await supabase.rpc('qm_purchase',params:{'op':'estimate','target':widget.shop['id'],'data':{'minutes':minutes}});}
              catch(_){result='وخت ثبت نه شو.';}
              if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(result)));
            }),
            MarketBanner(title: widget.shop['name']?.toString() ?? 'زما دوکان',
              subtitle: 'خپل محصولات او فرمایشونه دلته اداره کړه.', icon: Icons.storefront_rounded),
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
            const SellerMarketDirectoryPreview(),
            const SizedBox(height: 12),
            const Text('یادونه',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            const SizedBox(height: 8),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline, color: brandGreen),
                title: Text('د فرمایش حالت یوازې په ټاکلي ترتیب بدل کړه.'),
                subtitle: Text(
                    'نوی ← منل شوی ← د چمتو کېدو په حال کې ← چمتو. بیا یې رایډر رسوي.'),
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

      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(icon, color: Theme.of(context).colorScheme.onPrimaryContainer, size: 23)),
            const SizedBox(height: 12),
            Text(value,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(title,
                style: const TextStyle( fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

PreferredSizeWidget pageSearch(String hint,TextEditingController controller,int page,bool more,ValueChanged<int> load){
  return PreferredSize(preferredSize:const Size.fromHeight(58),child:Padding(padding:const EdgeInsets.symmetric(horizontal:10),
    child:Row(children:[
      Expanded(child:TextField(controller:controller,textInputAction:TextInputAction.search,onSubmitted:(_)=>load(0),
        decoration:InputDecoration(hintText:hint,isDense:true,suffixIcon:IconButton(icon:const Icon(Icons.search),onPressed:()=>load(0))))),
      IconButton(tooltip:'مخکینی',onPressed:page>0?()=>load(page-1):null,icon:const Icon(Icons.arrow_back)),
      Text('${page+1}'),
      IconButton(tooltip:'بل',onPressed:more?()=>load(page+1):null,icon:const Icon(Icons.arrow_forward))
    ])));
}

class SellerOrdersScreen extends StatefulWidget {
  const SellerOrdersScreen({super.key, required this.shop});
  final Map<String, dynamic> shop;

  @override
  State<SellerOrdersScreen> createState() => _SellerOrdersScreenState();
}

class _SellerOrdersScreenState extends State<SellerOrdersScreen> {
  late Future<List<Map<String, dynamic>>> orders;
  final signals=OrderSignals();
  Timer? fallback;
  String? newest;
  bool checking=false;
  Future<void> checkNew()async{
    if(checking || !mounted)return;
    checking=true;
    try{
      final first=await supabase.from('orders').select('id,status').eq('shop_id',widget.shop['id'].toString()).order('placed_at',ascending:false).limit(1);
      if(!mounted)return;
      final id=first.isEmpty?'':first.first['id'].toString();
      if(newest!=null && id!=newest && first.isNotEmpty && first.first['status']=='placed'){
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      }
      newest=id;
      final future=loadOrders();
      final seq=revision;
      final rows=await future;
      if(mounted && seq==revision)setState(()=>orders=Future.value(rows));
    }catch(_){ /* Preserve visible orders on temporary connection loss. */ }
    finally{checking=false;}
  }
  String statusFilter = 'all';

  final search=TextEditingController();
  int page=0;
  String term='';
  bool more=false;
  int revision=0;
  void go(int n){
    setState((){
      page=n;
      term=search.text.trim();
      more=false;
      orders=loadOrders();
    });
  }
  List<Map<String,dynamic>> pageRows(List<Map<String,dynamic>> rows,int seq){
    if(mounted && seq==revision)setState(()=>more=rows.length>50);
    return rows.take(50).toList();
  }
  @override
  void dispose(){ search.dispose(); signals.dispose(); fallback?.cancel(); super.dispose(); }
  @override
  void initState() {
    super.initState();
    orders = loadOrders();
    signals.listen('seller-orders',checkNew);
    fallback=Timer.periodic(const Duration(seconds:45),(_){
      if(WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed)checkNew();
    });
  }

  Future<List<Map<String, dynamic>>> loadOrders() async {
    final seq=++revision;
    var query = supabase
        .from('orders')
        .select(
            'id,order_no,buyer_name,status,total,subtotal,delivery_fee,placed_at,delivery_address_label,delivery_province,delivery_district,delivery_street,payment_method,payment_status,note,order_items(product_name,qty,unit_price,line_total)')
        .eq('shop_id', widget.shop['id'].toString())
        ;
    if(term.isNotEmpty)query=query.ilike('order_no','%$term%');
    if(statusFilter!='all')query=query.eq('status',statusFilter);
    final rows=await query.order('placed_at',ascending:false).order('id').range(page*50,page*50+50);
    if(seq==revision && page==0 && term.isEmpty && statusFilter=='all')newest??=rows.isEmpty?'':rows.first['id'].toString();
    return pageRows(rows,seq);
  }

  Future<void> advanceOrder(Map<String, dynamic> order) async {
    final current = order['status']?.toString() ?? '';
    final next = SellerOrderWorkflow.nextStatus(current);
    if (next == null) return;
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
        'preparing' => 'چمتو وټاکه',
        _ => '',
      };

  Widget orderFilterChip(String value, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: statusFilter == value,
        onSelected: (_) {statusFilter=value;go(0);},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('د مشتریانو فرمایشونه'),bottom:pageSearch('د فرمایش شمېره',search,page,more,go)),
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

          final visibleRows = statusFilter == 'all'
              ? rows
              : rows.where((order) => order['status'] == statusFilter).toList();
          return RefreshIndicator(
            onRefresh: () async {
              final next = loadOrders();
              setState(() => orders = next);
              try {
                await next;
              } catch (_) {
                // FutureBuilder displays the request error.
              }
            },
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
                    title: Text("${order['buyer_name'] ?? 'پېرودونکی'} · ${order['order_no'].toString().split('').take(9).join()}", 
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${statusText(status)} • ${order['total']} AFN'),
                    childrenPadding:
                        const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      SelectableText(order['order_no'].toString(),textDirection:TextDirection.ltr),
                      if (['placed','accepted','preparing','ready','out_for_delivery'].contains(status))
                        TextButton.icon(icon:const Icon(Icons.phone_outlined),label:const Text('د سپارلو لپاره اړیکه'),onPressed:() async {
                          try{
                            final info=await supabase.rpc('qm_purchase',params:{'op':'contact','target':order['id'],'data':{}});
                            if(!context.mounted)return;
                            await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
                              title:Text(info['recipient']??'شمېره نه ده ثبت شوې'),
                              content:SelectableText(info['phone']??'—',textDirection:TextDirection.ltr),
                              actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('بندول'))]));
                          }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اړیکه ترلاسه نه شوه')));}
                        }),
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

  final search=TextEditingController();
  int page=0;
  String term='';
  bool more=false;
  int revision=0;
  void go(int n){
    setState((){
      page=n;
      term=search.text.trim();
      more=false;
      products=loadProducts();
    });
  }
  List<Map<String,dynamic>> pageRows(List<Map<String,dynamic>> rows,int seq){
    if(mounted && seq==revision)setState(()=>more=rows.length>50);
    return rows.take(50).toList();
  }
  @override
  void dispose(){ search.dispose();  super.dispose(); }
  @override
  void initState() {
    super.initState();
    products = loadProducts();
  }

  Future<List<Map<String, dynamic>>> loadProducts() async {
    final seq=++revision;
    final offset=page*50;
    final pattern=term;
    Future<List<Map<String,dynamic>>> request(bool offers) async {
      var query=supabase
        .from('products')
        .select(
            'id,name,description,unit,price,updated_at,${offers ? 'regular_price,' : ''}stock_qty,weight_kg,is_listed,deleted_at,product_images(url,sort_order)')
        .eq('shop_id', widget.shop['id'].toString())
        .isFilter('deleted_at',null);
      if(pattern.isNotEmpty)query=query.ilike('name','%$pattern%');
      return pageRows(await query.order('updated_at', ascending:false).order('id').range(offset,offset+50),seq);
    }
    final List<Map<String, dynamic>> rows;
    try {
      rows = await request(true);
    } on PostgrestException catch (e) {
      if (e.code != '42703' && e.code != 'PGRST204') rethrow;
      return (await request(false)).where((p) => p['deleted_at'] == null).toList();
    }
    return List<Map<String, dynamic>>.from(rows)
        .where((p) => p['deleted_at'] == null)
        .toList();
  }

  Future<void> refreshProducts() async {
    final next = loadProducts();
    setState(() => products = next);
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the request error.
    }
  }

  Future<void> addProduct() async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AddProductDialog(shopId: widget.shop['id'].toString()),
    );
    if (saved == true && mounted) unawaited(refreshProducts());
  }

  Future<void> offer(Map<String, dynamic> product) async {
    final old = product['price'] as int;
    final regular = product['regular_price'] as int?;
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => OfferDialog(price: old, original: regular),
    );
    if (selected == null || !mounted) return;
    try {
      final changed = await supabase.from('products').update({
        'regular_price': regular == null ? old : null,
        'price': selected,
      }).eq('id', product['id'].toString()).eq('shop_id', widget.shop['id'].toString())
        .eq('price', old).eq('updated_at', product['updated_at'].toString())
        .select('id').single();
      if (!mounted || changed['id'] != product['id']) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('بیه تازه شوه.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('بیه بدله نه شوه. وروستۍ بیه وګوره او بیا هڅه وکړه.')));
    }
    if (mounted) await refreshProducts();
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
    if (saved == true && mounted) unawaited(refreshProducts());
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
        unawaited(refreshProducts());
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
        unawaited(refreshProducts());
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
      appBar: AppBar(title: const Text('زما محصولات'),bottom:pageSearch('د توکي نوم',search,page,more,go)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addProduct,
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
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
            onRefresh: refreshProducts,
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
                                fit: BoxFit.cover, cacheWidth: 162, cacheHeight: 162,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.image_not_supported))),
                    title: Text(product['name'].toString()),
                    isThreeLine:true,
                    subtitle: Text(
                        '${product['price']} AFN • ${(product['stock_qty'] as num)<=5?'⚠ لږه موجودي':'موجودي'} ${product['stock_qty'].toString().replaceFirst(RegExp(r'\.0+$'),'')} • ${product['unit']=='piece'?'دانه':product['unit']} • ${listed ? 'په بازار کې' : 'پټ شوی'}'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') editProduct(product);
                        if (action == 'offer') offer(product);
                        if (action == 'stock') addStock(product);
                        if (action == 'delete') deleteProduct(product);
                      },
                      itemBuilder: (_) => [
                        if (product.containsKey('regular_price') && (product['price'] as int) > 0)
                          PopupMenuItem(value: 'offer', child: ListTile(dense: true,
                            leading: const Icon(Icons.local_offer_outlined),
                            title: Text(product['regular_price'] == null ? 'تخفیف ورکړه' : 'تخفیف ختم کړه'))),
                        const PopupMenuItem(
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
  List<XFile> additionalImages = [];

  List<Map<String, dynamic>> get existingImages {
    final raw = widget.product['product_images'];
    if (raw is! List) return [];
    final rows = raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['url'] != null && item['url'].toString().isNotEmpty)
        .toList();
    rows.sort((a, b) =>
        ((a['sort_order'] as num?)?.toInt() ?? 0)
            .compareTo((b['sort_order'] as num?)?.toInt() ?? 0));
    return rows;
  }

  Future<void> chooseAdditionalImages() async {
    final remaining = 5 - existingImages.length - additionalImages.length;
    if (remaining <= 0) return;
    final picked = await ImagePicker().pickMultiImage(
      imageQuality: 80,
      maxWidth: 1200,
      maxHeight: 1200,
    );
    if (picked.isNotEmpty && mounted) {
      setState(() => additionalImages.addAll(picked.take(remaining)));
      if (picked.length > remaining) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('یوازې $remaining نور انځورونه اضافه کولای شې.'),
        ));
      }
    }
  }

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
      if(isListed && (description.text.trim().length<10 || existingImages.length+additionalImages.length<3)){
        setState(()=>error='د خپرولو لپاره پښتو تفصیل او درې انځورونه اړین دي.');return;
      }
      await supabase.from('products').update({
        'name': name.text.trim(),
        'description': description.text.trim(),
        'price': int.parse(price.text.trim()),
        'unit': unit,
        'weight_kg': double.parse(weight.text.trim()),
        'is_listed': isListed && existingImages.length>=3,
      }).eq('id', widget.product['id'].toString())
        .eq('shop_id', widget.shopId);

      var failedImageUploads = 0;
      for (var index = 0; index < additionalImages.length; index++) {
        final selected = additionalImages[index];
        try {
          final lowerName = selected.name.toLowerCase();
          final extension = lowerName.endsWith('.png')
              ? 'png'
              : lowerName.endsWith('.webp')
                  ? 'webp'
                  : 'jpg';
          final contentType = extension == 'png'
              ? 'image/png'
              : extension == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg';
          final path =
              '${widget.shopId}/${widget.product['id']}/${DateTime.now().microsecondsSinceEpoch}_$index.$extension';
          await supabase.storage.from('product-media').uploadBinary(
                path,
                await selected.readAsBytes(),
                fileOptions: FileOptions(
                  contentType: contentType,
                  upsert: false,
                ),
              );
          final publicUrl =
              supabase.storage.from('product-media').getPublicUrl(path);
          await supabase.from('product_images').insert({
            'product_id': widget.product['id'].toString(),
            'url': publicUrl,
            'sort_order': existingImages.length + index,
          });
        } catch (_) {
          failedImageUploads++;
        }
      }
      if(isListed && existingImages.length<3 && existingImages.length+additionalImages.length-failedImageUploads>=3){
        await supabase.from('products').update({'is_listed':true}).eq('id',widget.product['id'].toString());
      }
      if (failedImageUploads > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'بدلونونه ثبت شول، خو $failedImageUploads انځورونه اپلوډ نه شول.',
          ),
        ));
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
                  decoration: const InputDecoration(labelText:'پښتو تفصیل',hintText:'اندازه، مواد، رنګ او د کوم ماډل لپاره دی؟',helperText:'۳ تر ۵ روښانه انځورونه ورزیات کړه. اصلي برانډ یوازې په ثبوت ولیکه.',helperMaxLines:3),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: price,
                  readOnly: widget.product['regular_price'] != null,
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
                    DropdownMenuItem(value: 'piece', child: Text('دانه')),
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
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy ||
                          existingImages.length + additionalImages.length >= 6
                      ? null
                      : chooseAdditionalImages,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    'نور انځورونه اضافه کړه (${existingImages.length + additionalImages.length}/5)',
                  ),
                ),
                if (existingImages.isNotEmpty || additionalImages.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final item in existingImages)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              item['url'].toString(),
                              width: 58,
                              height: 58,
                              fit: BoxFit.cover, cacheWidth: 174, cacheHeight: 174,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                width: 58,
                                height: 58,
                                child: Icon(Icons.image_not_supported_outlined),
                              ),
                            ),
                          ),
                        for (var index = 0; index < additionalImages.length; index++)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.file(
                                  File(additionalImages[index].path),
                                  width: 58,
                                  height: 58,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: 1,
                                left: 1,
                                child: InkWell(
                                  onTap: busy
                                      ? null
                                      : () => setState(
                                          () => additionalImages.removeAt(index)),
                                  child: const CircleAvatar(
                                    radius: 10,
                                    backgroundColor: Colors.black54,
                                    child: Icon(Icons.close,
                                        size: 12, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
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
  List<XFile> images = [];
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

  Future<void> chooseImages() async {
    final picked = await ImagePicker().pickMultiImage(
      imageQuality: 85,
      maxWidth: 1600,
    );
    if (picked.isNotEmpty && mounted) {
      setState(() => images = picked.take(5).toList());
      if (picked.length > 5) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('یوازې ۵ انځورونه انتخابېدای شي.'),
        ));
      }
    }
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    if(images.length<3 || description.text.trim().length<10){
      setState(()=>error='پښتو تفصیل او لږ تر لږه درې انځورونه اړین دي.');return;
    }
    setState(() {busy=true;error=null;});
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
            'is_listed': false,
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

      var failedImageUploads = 0;
      for (var index = 0; index < images.length; index++) {
        final selected = images[index];
        try {
          final lowerName = selected.name.toLowerCase();
          final extension = lowerName.endsWith('.png')
              ? 'png'
              : lowerName.endsWith('.webp')
                  ? 'webp'
                  : 'jpg';
          final contentType = extension == 'png'
              ? 'image/png'
              : extension == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg';
          final path =
              '${widget.shopId}/$productId/${DateTime.now().microsecondsSinceEpoch}_$index.$extension';
          await supabase.storage.from('product-media').uploadBinary(
                path,
                await selected.readAsBytes(),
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
            'sort_order': index,
          });
        } catch (_) {
          failedImageUploads++;
        }
      }
      if(images.length-failedImageUploads>=3){
        await supabase.from('products').update({'is_listed':true}).eq('id',productId);
      }
      if (failedImageUploads > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'محصول ثبت شو، خو $failedImageUploads انځورونه اپلوډ نه شول.',
          ),
        ));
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
                      const InputDecoration(labelText:'پښتو تفصیل',hintText:'اندازه، مواد، رنګ او د کوم ماډل لپاره دی؟',helperText:'۳ تر ۵ روښانه انځورونه ورزیات کړه. اصلي برانډ یوازې په ثبوت ولیکه.',helperMaxLines:3),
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
                    DropdownMenuItem(value: 'piece', child: Text('دانه')),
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
                  onPressed: busy ? null : chooseImages,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(images.isEmpty
                      ? 'له ۳ تر ۵ انځورونه غوره کړه'
                      : '${images.length} انځورونه انتخاب شوي'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'مخ، شا او د اندازې روښانه انځورونه ورزیات کړه.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
                if (images.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: images.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) => Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(
                              File(images[index].path),
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            top: 2,
                            left: 2,
                            child: InkWell(
                              onTap: busy
                                  ? null
                                  : () => setState(() => images.removeAt(index)),
                              child: const CircleAvatar(
                                radius: 11,
                                backgroundColor: Colors.black54,
                                child: Icon(Icons.close,
                                    size: 14, color: Colors.white),
                              ),
                            ),
                          ),
                          if (index == 0)
                            const Positioned(
                              bottom: 0,
                              right: 0,
                              left: 0,
                              child: ColoredBox(
                                color: Colors.black54,
                                child: Text(
                                  'اصلي',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 10),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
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
    return WalletSnapshot.fromRows(
      reservedTotal: (await marketOps('reserved',shopId) as num).toInt(),
      balanceRow: balanceRow,
      payouts: payouts,
      transactions: transactions,
    );
  }

  Future<void> refreshWallet() async {
    final next = loadWallet();
    setState(() => snapshot = next);
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the request error.
    }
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
      await refreshWallet();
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
      appBar: AppBar(title: const Text('د پلورونکي والټ')),
      body: FutureBuilder<WalletSnapshot>(
        future: snapshot,
        builder: (context, state) {
          if (state.hasError) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text('والټ خلاص نه شو: ${state.error}'),
            ));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = state.data!;
          return RefreshIndicator(
            onRefresh: refreshWallet,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: marketGradient(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('د دوکان ټوله شتمني',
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
                              label: 'د ایستلو په تمه',
                              amount: data.reserved,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if(data.reserved>0)const Text('د ایستلو غوښتنې تر پرېکړې پورې له شته پیسو بېلې ساتل کېږي. وخت د کابل دی.'),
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
                              '${payoutStatus(p['status'].toString())} • ${kabulStamp(p['requested_at'])}${p['note'] == null ? '' : '\n${p['note']}'}'),
                          isThreeLine: p['note'] != null,
                        ),
                      )),
                const SizedBox(height: 22),
                const Text('د والټ راکړې ورکړې',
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
                          color: positive ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error,
                        ),
                        title: Text(transactionLabel(t['type'].toString())),
                        subtitle: Text(
                            '${t['description'] ?? ''} • ${kabulStamp(t['created_at'])}'),
                        trailing: Text(
                          '${positive ? '+' : ''}${amount} AFN',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: positive ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error,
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

  Future<void> refreshNotifications() async {
    final next = loadNotifications();
    setState(() => notifications = next);
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the request error.
    }
  }

  Future<void> markRead(Map<String, dynamic> notification) async {
    if (notification['is_read'] == true) return;
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('id', notification['id'].toString())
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
                      color: brandGreen,
                    ),
                    title: Text(
                      item['title'].toString(),
                      style: TextStyle(
                          fontWeight:
                              read ? FontWeight.normal : FontWeight.bold),
                    ),
                    subtitle: Text(
                        '${item['body']}\n${kabulStamp(item['created_at'])}'),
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
      appBar: AppBar(title: const Text('د پلورونکي حساب'), actions: const [AppearanceButton()]),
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
                    title: Text('برېښنالیک'),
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
            onPressed: () => requestAccountDeletion(context, 'seller'),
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
            const CircularProgressIndicator(),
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
                onPressed: () => signOutWithFeedback(context),
                child: const Text('Logout'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OfferDialog extends StatefulWidget {
  const OfferDialog({super.key, required this.price, this.original});
  final int price;
  final int? original;
  @override
  State<OfferDialog> createState() => _OfferDialogState();
}

class _OfferDialogState extends State<OfferDialog> {
  int? proposed;
  @override
  Widget build(BuildContext context) {
    final value = widget.original ?? proposed;
    final valid = value != null && value > 0 &&
        (widget.original != null || value < widget.price);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.original == null ? 'تخفیف ورکړه' : 'تخفیف ختم کړه'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('اوسنۍ بیه: ${widget.price} AFN'),
        if (widget.original == null)
          TextField(keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'نوې ټیټه بیه (AFN)'),
            onChanged: (text) => setState(() => proposed = int.tryParse(text.trim()))),
        if (valid) Text('له تایید وروسته بیه: $value AFN'),
        if (valid && widget.original == null) Text('تخفیف: ${widget.price - value} AFN'),
        if (widget.original == null) const Text('تخفیف تر هغه پاتې کېږي چې پخپله یې ختم کړې.'),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('بېرته')),
        FilledButton(onPressed: valid ? () => Navigator.pop(context, value) : null,
          child: const Text('بیه تایید کړه')),
      ],
    );
  }
}

String kabulStamp(Object? raw){
 final dt=DateTime.tryParse(raw.toString())?.toUtc().add(const Duration(hours:4,minutes:30));
 return dt==null?'—':'\u2066${dt.toIso8601String().substring(0,16).replaceFirst("T"," ")}\u2069';
}
