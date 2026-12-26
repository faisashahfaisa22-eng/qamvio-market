import 'control_center.dart';
import 'package:qamvio_ui/qamvio_ui.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/app_config.dart';
import 'package:qamvio_core/auth_error_message.dart';
import 'core/secure_auth_storage.dart';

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
    runApp(const QamvioAdminApp());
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
                'QAMVIO ADMIN له سرور سره وصل نه شو. انټرنېټ وګوره او اپلیکیشن بیا خلاص کړه.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
const brandGreen = Color(0xFF087A50);



class QamvioAdminApp extends StatelessWidget {
  const QamvioAdminApp({super.key});

  @override
  Widget build(BuildContext context) => MarketFrame(
    title: 'QAMVIO ADMIN',
    home: StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final id = supabase.auth.currentUser?.id;
        if (id == null) return const AdminLogin();
        return AdminGate(
          key: ValueKey(id),
          check: () async => await supabase.rpc('qm_is_admin') == true &&
              supabase.auth.currentUser?.id == id,
          dashboard: (ctx) => ControlHome(
            approvals: (_) => const AdminShopApprovalScreen(),
            logout: () => signOutWithFeedback(ctx),
          ),
        );
      },
    ),
  );
}

class AdminGate extends StatefulWidget {
  const AdminGate({super.key, required this.check, required this.dashboard});
  final Future<bool> Function() check;
  final WidgetBuilder dashboard;
  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  late Future<bool> permission = widget.check();
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: permission,
    builder: (context, result) {
      if (result.connectionState != ConnectionState.done) {
        return const LoadingScreen(message: 'د اډمین اجازه کتل کېږي…');
      }
      if (result.hasError || result.data != true) {
        return ErrorScreen(
          message: result.hasError ? 'اړیکه وګوره او بیا هڅه وکړه.' : 'دا حساب د اډمین اجازه نه لري.',
          onRetry: () => setState(() => permission = widget.check()),
        );
      }
      return widget.dashboard(context);
    },
  );
}

class AdminLogin extends StatefulWidget {
  const AdminLogin({super.key});
  @override
  State<AdminLogin> createState() => _AdminLoginState();
}

class _AdminLoginState extends State<AdminLogin> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool sending = false;
  bool hidden = true;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (sending) return;
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      setState(() => error = 'ایمیل او پټنوم ولیکه.');
      return;
    }
    setState(() { sending = true; error = null; });
    try {
      await supabase.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authErrorMessage(e.message));
    } catch (_) {
      if (mounted) setState(() => error = 'اړیکه وګوره او بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const MarketTitle('ADMIN', logo: 'assets/qamvio_admin.webp'), actions: const [QamvioAboutButton(), AppearanceButton()]),
    body: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
        child: Card(child: Padding(padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset('assets/qamvio_admin.webp', width: 96, height: 96,
                semanticLabel: 'QAMVIO ADMIN'),
            ),
            const SizedBox(height: 12),
            Text('د اډمین حساب', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 24),
            TextField(controller: email, keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr, textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'ایمیل', prefixIcon: Icon(Icons.mail_outline))),
            const SizedBox(height: 16),
            TextField(controller: password, obscureText: hidden, autocorrect: false,
              enableSuggestions: false, textDirection: TextDirection.ltr,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(labelText: 'پټنوم', prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(onPressed: () => setState(() => hidden = !hidden),
                  icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
            if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 24),
            SizedBox(width: double.infinity, child: FilledButton(
              onPressed: sending ? null : submit, child: Text(sending ? 'انتظار…' : 'ننوتل'))),
          ]),
        )),
      ),
    )),
  );
}

Future<void> signOutWithFeedback(BuildContext context) async {
  try {
    await supabase.auth.signOut(scope: SignOutScope.local);
    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('له حسابه وتل بشپړ نه شول. بیا هڅه وکړه.')),
      );
    }
  }
}

class AdminShopApprovalScreen extends StatefulWidget {
  const AdminShopApprovalScreen({super.key});

  @override
  State<AdminShopApprovalScreen> createState() =>
      _AdminShopApprovalScreenState();
}

class _AdminShopApprovalScreenState extends State<AdminShopApprovalScreen> {
  late Future<List<Map<String, dynamic>>> shopsFuture;
  late Future<Map<String, dynamic>> riderPresenceFuture;
  Timer? riderPresencePolling;
  String? busyShopId;
  String? error;

  @override
  void initState() {
    super.initState();
    shopsFuture = loadPendingShops();
    riderPresenceFuture = loadRiderPresence();
    riderPresencePolling = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        setState(() => riderPresenceFuture = loadRiderPresence());
      }
    });
  }

  @override
  void dispose() {
    riderPresencePolling?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> loadRiderPresence() async {
    final result = await supabase.rpc('qm_admin_rider_presence');
    return Map<String, dynamic>.from(result as Map);
  }

  Future<void> refreshRiderPresence() async {
    setState(() => riderPresenceFuture = loadRiderPresence());
    try {
      await riderPresenceFuture;
    } catch (_) {
      // The presence panel displays its own retry state.
    }
  }

  Future<List<Map<String, dynamic>>> loadPendingShops() async {
    final result = await supabase.rpc(
      'qm_admin_list_shops',
      params: {
        'p_status': 'pending',
        'p_search': null,
        'p_limit': 50,
        'p_offset': 0,
      },
    );
    return List<Map<String, dynamic>>.from(result as List);
  }

  Future<void> decideShop(Map<String, dynamic> shop, {required bool approve}) async {
    if (busyShopId != null) return;
    final shopId = shop['shop_id'].toString();
    final name = shop['shop_name']?.toString() ?? 'دوکان';
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'دوکان تاییدوې؟' : 'غوښتنه ردوې؟'),
        content: Text(approve
            ? 'د «$name» له تایید وروسته پلورونکی کولای شي محصولات زیات کړي او فرمایشونه مدیریت کړي.'
            : 'د «$name» غوښتنه به رد شي او دوکان به غیر فعال پاتې شي. پلورونکي ته به خبر ورکړل شي.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('بېرته'),
          ),
          FilledButton(
            style: approve ? null : FilledButton.styleFrom(
              backgroundColor: colors.error, foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(approve ? 'هو، تایید یې کړه' : 'هو، رد یې کړه'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || busyShopId != null) return;
    setState(() {
      busyShopId = shopId;
      error = null;
    });
    try {
      // The existing admin RPC also accepts active shops. Recheck the queue
      // after confirmation to catch decisions made while the dialog was open.
      final pending = await loadPendingShops();
      if (!mounted) return;
      if (!pending.any((row) => row['shop_id'].toString() == shopId)) {
        setState(() {
          shopsFuture = Future.value(pending);
          error = 'دا غوښتنه په اوسني لېست کې نشته. پرېکړه ونه شوه.';
        });
        return;
      }
      final status = approve ? 'approved' : 'suspended';
      final result = await supabase.rpc(
        'qm_admin_approve_shop',
        params: {
          'p_shop_id': shopId,
          'p_status': status,
          'p_commission_pct': null,
          'p_note': approve
              ? 'ستاسو دوکان په QAMVIO کې تایید شو. اوس محصولات اضافه کولای شئ.'
              : 'ستاسو د دوکان غوښتنه رد شوه. د معلوماتو لپاره له ملاتړ سره اړیکه ونیسئ.',
        },
      );
      if (!mounted) return;
      if (result != status) {
        setState(() => error = 'پایله روښانه نه ده. لېست بیا تازه کړئ.');
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approve
            ? 'د «$name» دوکان تایید شو.'
            : 'د «$name» غوښتنه رد شوه.')),
      );
      setState(() => shopsFuture = loadPendingShops());
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authErrorMessage(e.message));
    } catch (_) {
      if (mounted) {
        setState(() => error = 'پرېکړه تایید نه شوه. لېست بیا تازه کړئ.');
      }
    } finally {
      if (mounted) setState(() => busyShopId = null);
    }
  }

  Future<void> refresh() async {
    setState(() {
      error = null;
      shopsFuture = loadPendingShops();
      riderPresenceFuture = loadRiderPresence();
    });
    try {
      await Future.wait([shopsFuture, riderPresenceFuture]);
    } catch (_) {
      // The FutureBuilders display their own error states.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const MarketTitle('ADMIN', logo: 'assets/qamvio_admin.webp'),
        actions: [
          const QamvioAboutButton(),
          const AppearanceButton(),
          IconButton(
            tooltip: 'بیا تازه کړه',
            onPressed: refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'له حسابه ووځه',
            onPressed: () => signOutWithFeedback(context),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: shopsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingScreen(message: 'د Seller غوښتنې لوډ کېږي...');
          }
          if (snapshot.hasError) {
            return ErrorScreen(
              message: snapshot.error.toString(),
              onRetry: refresh,
            );
          }
          final shops = snapshot.data ?? [];
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                RiderRequests(onReviewed: refreshRiderPresence),
                FutureBuilder<Map<String, dynamic>>(
                  future: riderPresenceFuture,
                  builder: (context, presenceSnapshot) {
                    if (presenceSnapshot.connectionState != ConnectionState.done) {
                      return const Card(
                        child: ListTile(
                          leading: CircularProgressIndicator(),
                          title: Text('د ډرایورانو حالت'),
                          subtitle: Text('معلومات تازه کېږي...'),
                        ),
                      );
                    }
                    if (presenceSnapshot.hasError) {
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.error_outline, color: Colors.red),
                          title: const Text('د ډرایورانو حالت'),
                          subtitle: const Text('معلومات ترلاسه نه شول.'),
                          trailing: IconButton(
                            tooltip: 'بیا هڅه',
                            onPressed: refreshRiderPresence,
                            icon: const Icon(Icons.refresh),
                          ),
                        ),
                      );
                    }
                    final presence = presenceSnapshot.data ?? {};
                    final riders = List<Map<String, dynamic>>.from(
                      (presence['riders'] as List? ?? const [])
                          .map((item) => Map<String, dynamic>.from(item as Map)),
                    );
                    final total = (presence['total'] as num?)?.toInt() ?? riders.length;
                    final online = (presence['online'] as num?)?.toInt() ?? 0;
                    final busy = (presence['busy'] as num?)?.toInt() ?? 0;
                    final offline = (presence['offline'] as num?)?.toInt() ?? 0;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'د ډرایورانو حالت',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                            IconButton(
                              tooltip: 'تازه کړه',
                              onPressed: refreshRiderPresence,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 2.5,
                          children: [
                            _riderPresenceCount(context, 'ټول ډرایوران', total, Icons.groups_outlined, Theme.of(context).colorScheme.primary),
                            _riderPresenceCount(context, 'حاضر (Online)', online, Icons.circle, Colors.green),
                            _riderPresenceCount(context, 'په فرمایش بوخت', busy, Icons.delivery_dining, Colors.orange),
                            _riderPresenceCount(context, 'غیر حاضر (Offline)', offline, Icons.circle_outlined, Theme.of(context).colorScheme.outline),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (riders.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'تر اوسه تایید شوی ډرایور نشته.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ...riders.map((rider) {
                          final status = rider['status']?.toString() ?? 'offline';
                          final isOnline = status == 'online';
                          final isBusy = status == 'busy';
                          final statusText = isBusy
                              ? 'په فرمایش بوخت'
                              : isOnline
                                  ? 'حاضر'
                                  : 'غیر حاضر';
                          final statusColor = isBusy
                              ? Colors.orange
                              : isOnline
                                  ? Colors.green
                                  : Theme.of(context).colorScheme.outline;
                          final lastSeenRaw = rider['last_seen_at']?.toString();
                          final parsedLastSeen = lastSeenRaw == null
                              ? null
                              : DateTime.tryParse(lastSeenRaw)?.toLocal();
                          final lastSeenText = parsedLastSeen == null
                              ? 'مخکې فعالیت نه دی ثبت شوی'
                              : 'وروستی فعالیت: ${parsedLastSeen.toString().substring(0, 16)}';
                          final phone = rider['phone']?.toString() ?? '';
                          final zone = rider['zone']?.toString() ?? '';
                          final vehicle = [
                            rider['vehicle_type']?.toString(),
                            rider['vehicle_no']?.toString(),
                          ].where((value) => value != null && value.isNotEmpty).join(' · ');
                          final activeOrder = rider['active_order_no']?.toString() ?? '';
                          return Card(
                            margin: const EdgeInsets.only(top: 8),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: statusColor.withValues(alpha: 0.12),
                                child: Icon(Icons.delivery_dining, color: statusColor),
                              ),
                              title: Text(
                                rider['name']?.toString().isNotEmpty == true
                                    ? rider['name'].toString()
                                    : 'ډرایور',
                              ),
                              subtitle: Text([
                                if (phone.isNotEmpty) phone,
                                if (zone.isNotEmpty) zone,
                                if (vehicle.isNotEmpty) vehicle,
                                lastSeenText,
                                if (activeOrder.isNotEmpty) 'روان فرمایش: $activeOrder',
                              ].join(' · ')),
                              isThreeLine: true,
                              trailing: Chip(
                                label: Text(statusText),
                                side: BorderSide(color: statusColor.withValues(alpha: 0.45)),
                              ),
                            ),
                          );
                        }),
                        const SizedBox(height: 18),
                      ],
                    );
                  },
                ),
                MarketBanner(title: 'د پلورونکو غوښتنې', subtitle: 'د تایید په انتظار کې: ${shops.length}', icon: Icons.verified_user_outlined),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
                if (shops.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 56),
                    child: Column(
                      children: [
                        Icon(Icons.check_circle_outline,
                            color: brandGreen, size: 60),
                        SizedBox(height: 12),
                        Text(
                          'اوس مهال د تایید لپاره نوې غوښتنه نشته.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                ...shops.map((shop) {
                  final shopId = shop['shop_id'].toString();
                  final isBusy = busyShopId == shopId;
                  return Card(
                    margin: const EdgeInsets.only(top: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const CircleAvatar(
                                backgroundColor: Color(0xFFE4F3EC),
                                child: Icon(Icons.storefront,
                                    color: brandGreen),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      shop['shop_name']?.toString() ?? 'دوکان',
                                      style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      shop['owner_name']?.toString() ?? '',
                                      style: const TextStyle(
                                          fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                              const Chip(label: Text('Pending')),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _adminDetail('ولسوالي', shop['district']),
                          _adminDetail('پېژندنه', shop['description']),
                          _adminDetail('د ثبت حالت', 'د تایید په انتظار'),
                          const SizedBox(height: 14),
                          if (isBusy)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else ...[
                            FilledButton.icon(
                              onPressed: busyShopId != null
                                  ? null
                                  : () => decideShop(shop, approve: true),
                              icon: const Icon(Icons.check_circle_outline),
                              label: const Text('تایید کړه (Approve)'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Theme.of(context).colorScheme.error,
                                side: BorderSide(color: Theme.of(context).colorScheme.error),
                              ),
                              onPressed: busyShopId != null
                                  ? null
                                  : () => decideShop(shop, approve: false),
                              icon: const Icon(Icons.cancel_outlined),
                              label: const Text('رد کړه (Deny)'),
                            ),
                          ],
                        ],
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

  Widget _riderPresenceCount(
    BuildContext context,
    String label,
    int count,
    IconData icon,
    Color color,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    count.toString(),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _adminDetail(String label, dynamic value) {
    final textValue = value?.toString().trim() ?? '';
    if (textValue.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(label,
                style: const TextStyle(fontSize: 13)),
          ),
          Expanded(child: Text(textValue)),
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

class RiderRequests extends StatefulWidget {
  const RiderRequests({super.key, required this.onReviewed});
  final Future<void> Function() onReviewed;
  @override
  State<RiderRequests> createState() => _RiderRequestsState();
}

class _RiderRequestsState extends State<RiderRequests> {
  Timer? timer;
  List<dynamic>? rows;
  bool busy = false;
  String? failure;

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load({String? id, bool? approve}) async {
    if (busy) return;
    setState(() { busy = true; failure = null; });
    try {
      final result = await supabase.rpc('qm_admin_rider_requests', params: {
        if (id != null) 'p_request': id,
        if (id != null) 'p_approve': approve,
      });
      if (!mounted) return;
      rows = List<dynamic>.from(result as List);
      if (id != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(approve == true ? 'ډرایور فعال شو.' : 'غوښتنه رد شوه.')));
        await widget.onReviewed();
      }
    } catch (_) {
      failure = 'غوښتنې تازه کړه او د حساب او سیمې حالت وګوره.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(Map row, bool approve) async {
    final label = approve ? 'تایید' : 'رد';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('غوښتنه $label کوې؟'),
      content: SingleChildScrollView(child: Text(
        "${row['email']}\n${row['phone']}\n${row['zone']}\n"
        "شمېره په SMS نه ده تایید شوې. د تایید مخکې له ډرایور سره اړیکه ونیسه.")),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بېرته')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(label)),
      ],
    ));
    if (mounted && ok == true) await load(id: row['id'], approve: approve);
  }

  @override
  Widget build(BuildContext context) => Card(child: Column(children: [
    ListTile(leading: const Icon(Icons.delivery_dining),
      title: Text("د ډرایورانو غوښتنې (${rows?.length ?? '…'})"),
      trailing: IconButton(onPressed: busy ? null : () => load(), icon: const Icon(Icons.refresh))),
    if (busy) const LinearProgressIndicator(),
    if (failure != null) Text(failure!),
    for (final row in rows ?? const [])
      Padding(padding: const EdgeInsets.all(14), child: Column(children: [
        Text(row['email'], textDirection: TextDirection.ltr),
        SelectableText(row['phone'], textDirection: TextDirection.ltr),
        Text(row['zone']),
        if (row['self'] == true) const Text('بل اډمین باید دا غوښتنه وارزوي.')
        else Wrap(spacing: 10, children: [
          FilledButton(onPressed: busy ? null : () => decide(row, true),
            child: const Text('تایید (Approve)')),
          OutlinedButton(onPressed: busy ? null : () => decide(row, false),
            child: const Text('رد (Deny)')),
        ]),
        const Divider(),
      ])),
  ]));
}
