import 'location_tracker.dart';
import 'package:qamvio_ui/qamvio_ui.dart';
import 'assigned_jobs.dart';
import 'delivery_dialog.dart';
import 'dart:async';
import 'app_config.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabasePublishableKey);
  runApp(const MarketFrame(title: 'QAMVIO RIDER', home: RiderHome()));
}

class RiderHome extends StatefulWidget {
  const RiderHome({super.key});
  @override
  State<RiderHome> createState() => _RiderHomeState();
}
class _RiderHomeState extends State<RiderHome> {
  final db = Supabase.instance.client;
  final email = TextEditingController(), password = TextEditingController();
  List<dynamic> jobs = [];
  List<dynamic> offers = [];
  bool busy = false;
  bool riderReady = false;
  bool needsApproval = false;
  bool isOnline = false;
  bool isBusyOnDelivery = false;
  late final tracker = RiderLocationTracker(db);
  StreamSubscription<AuthState>? sessionEvents;
  Timer? polling;
  final dismissed = <String>{};
  String? error;
  @override
  void initState() {
    super.initState();
    tracker.addListener(() { if (mounted) setState(() {}); });
    sessionEvents = db.auth.onAuthStateChange.listen((event) {
      if (mounted && event.session == null) tracker.stop();
    });
    if (db.auth.currentSession != null) refresh();
    polling = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || db.auth.currentSession == null || !riderReady || needsApproval) return;
      sendHeartbeat();
      if (!busy) refresh();
    });
  }
  @override
  void dispose() {
    polling?.cancel();
    sessionEvents?.cancel();
    tracker.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> sendHeartbeat() async {
    if (!riderReady || db.auth.currentSession == null) return;
    try {
      await db.rpc('qm_rider_heartbeat');
    } catch (_) {
      // A failed heartbeat is reflected as Offline by the Admin dashboard
      // once the 90-second presence window expires.
    }
  }
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await action();
    } on PostgrestException catch (e) {
      if (mounted && e.message.toLowerCase().contains('not assigned to this rider')) {
        await tracker.stop();
        if (!mounted) return;
        setState(() {
          jobs = [];
          error = 'دا فرمایش نور ستا په نوم نه دی. لېست تازه کړه.';
        });
      } else if (mounted) {
        setState(() => error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> load() async {
    // An admin can read all order details. Check rider eligibility first.
    try {
      final uid = db.auth.currentUser!.id;
      // Refresh presence before loading offers so a returning online Rider
      // can re-establish a fresh heartbeat after reopening the app.
      await db.rpc('qm_rider_heartbeat');
      final presenceResult = await db.rpc('qm_rider_get_presence');
      final presence = Map<String, dynamic>.from(presenceResult as Map);
      final available = await db.rpc('qm_rider_available_jobs');
      final admin = await db.rpc('qm_is_admin');
      if (admin is! bool) throw StateError('د حساب اجازه معلومه نه شوه.');
      final allowed = admin
          ? await assignedIds(uid, (status, offset) async {
              final page = await db.rpc('qm_admin_list_deliveries', params: {
                'p_status': status, 'p_limit': 100, 'p_offset': offset,
              }).select('delivery_id,rider_id');
              return page;
            })
          : null;
      final List<dynamic> result;
      if (allowed == null) {
        result = await db.rpc('qm_rider_order_details_v2') as List;
      } else if (allowed.isEmpty) {
        result = [];
      } else {
        result = await db.rpc('qm_rider_order_details_v2')
            .inFilter('delivery_id', allowed.toList()) as List;
      }
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() {
        riderReady = true;
        needsApproval = false;
        isOnline = presence['is_available'] == true;
        isBusyOnDelivery = presence['has_active_delivery'] == true;
        jobs = activeJobs(result, allowed);
        offers = List<dynamic>.from(available as List);
      });
      if (!jobs.any((j) => j['delivery_status'] == 'picked_up' &&
          j['delivery_id'] == tracker.deliveryId)) await tracker.stop();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        riderReady = false;
        isOnline = false;
        isBusyOnDelivery = false;
        jobs = [];
        offers = [];
        needsApproval = e.message.contains('Active rider account required') ||
            e.message.contains('Rider profile not found');
      });
      await tracker.stop();
      if (!needsApproval) rethrow;
    }
  }
  Widget sharingPanel(String id) {
    final here = tracker.deliveryId == id;
    final state = here ? tracker.state : TrackingState.off;
    final settings = state == TrackingState.needsPermission || state == TrackingState.serviceDisabled;
    return Column(children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('ژوندی موقعیت شریکول'),
        subtitle: Text(switch (state) {
          TrackingState.off => 'یوازې د دې فرمایش له پېرودونکي سره، حتی که بل اپ خلاص کړې.',
          TrackingState.connecting => 'د GPS سیګنال ته انتظار دی…',
          TrackingState.active => 'موقعیت له پېرودونکي سره شریکېږي.',
          TrackingState.needsPermission => 'د موقعیت اجازه ورکړه، بیا هڅه وکړه.',
          TrackingState.serviceDisabled => 'GPS فعال کړه، بیا هڅه وکړه.',
          TrackingState.failed => 'موقعیت ونه لېږل شو. انټرنېټ او GPS وګوره.',
        }),
        value: here,
        onChanged: here ? (_) => tracker.stop() :
            busy || tracker.deliveryId != null ? null : (_) => tracker.start(id),
      ),
      if (settings || state == TrackingState.failed)
        Wrap(children: [
          if (settings) TextButton(onPressed: tracker.openSettings, child: const Text('تنظیمات')),
          TextButton(onPressed: busy ? null : () => tracker.start(id), child: const Text('بیا هڅه')),
        ]),
    ]);
  }

  Future<void> refresh() => run(load);
  Future<void> completeWithOtp(dynamic job) async {
    await run(() async {
      final deliveryId = job['delivery_id']?.toString();
      final expected = int.tryParse(job['cod_to_collect']?.toString() ?? '');
      if (deliveryId == null || expected == null || expected < 0) {
        throw StateError('د فرمایش یا COD معلومات نشته.');
      }
      final entry = await showDialog<DeliveryEntry>(
        context: context,
        barrierDismissible: false,
        builder: (_) => DeliveryDialog(
          order: job['order_no'].toString(),
          expected: expected,
        ),
      );
      if (!mounted || entry == null) return;
      final (otp, cod) = entry;
      final result = await db.rpc('qm_rider_complete_delivery', params: {
        'p_delivery_id': deliveryId,
        'p_otp': otp,
        'p_cod_collected': cod,
      });
      if (result.toString() != 'delivered') {
        final message = switch (result.toString()) {
          'otp_invalid' => 'OTP ناسم دی. بیا یې وګوره.',
          'otp_locked' => 'د OTP هڅې ختمې شوې. له Admin سره اړیکه ونیسه.',
          'otp_expired' => 'OTP وخت تېر شوی. له مشتری وغواړه نوی کوډ واخلي.',
          'otp_unavailable' => 'OTP نور د دې تحویل لپاره معتبر نه دی.',
          'cod_mismatch' => 'د نغدو پیسو اندازه سمه نه ده.',
          _ => 'تحویل بشپړ نه شو: $result',
        };
        throw StateError(message);
      }
      if (!mounted) return;
      if (tracker.deliveryId == deliveryId) await tracker.stop();
      if (!mounted) return;
      setState(() => jobs.removeWhere((item) => item['delivery_id'] == deliveryId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سپارل او د پیسو ترلاسه کول ثبت شول.')),
      );
      await load();
    });
  }
  Future<void> callCustomer(dynamic job) async {
    final phone = (job['buyer_phone'] ?? '').toString().replaceAll(RegExp(r'[^0-9+]'), '');
    if (phone.isEmpty) throw StateError('Customer phone unavailable.');
    if (!await launchUrl(Uri(scheme: 'tel', path: phone), mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open phone dialer.');
    }
  }
  Future<void> navigate(dynamic job) async {
    final lat = double.tryParse(job['lat'].toString());
    final lng = double.tryParse(job['lng'].toString());
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
      throw StateError('Customer GPS coordinates are unavailable.');
    }
    final uri = Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '$lat,$lng', 'travelmode': 'driving'});
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open navigation.');
    }
  }
  @override
  Widget build(BuildContext context) {
    final signedIn = db.auth.currentSession != null;
    final visible = offers.where((o) => !dismissed.contains(o['order_id'].toString())).toList();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(appBar: AppBar(title: const MarketTitle('RIDER'), actions: [
      const AppearanceButton(),
      if (signedIn) IconButton(onPressed: busy ? null : () => run(() async { await tracker.stop(); await db.auth.signOut(scope: SignOutScope.local); riderReady = false; needsApproval = false; jobs = []; offers = []; dismissed.clear(); }), icon: const Icon(Icons.logout))
    ]), body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (!signedIn) ...[
        const MarketBanner(title: 'د ډرایور حساب', subtitle: 'خپل فرمایشونه او د سپارلو معلومات دلته وګوره.', icon: Icons.delivery_dining),
        const SizedBox(height: 24),
        TextField(controller: email, textDirection: TextDirection.ltr, keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'ایمیل', prefixIcon: Icon(Icons.mail_outline))),
        const SizedBox(height: 14),
        TextField(controller: password, textDirection: TextDirection.ltr, obscureText: true,
            decoration: const InputDecoration(labelText: 'پاسورډ', prefixIcon: Icon(Icons.lock_outline))),
        const SizedBox(height: 20),
        FilledButton(onPressed: busy ? null : () => run(() async { await db.auth.signInWithPassword(email: email.text.trim(), password: password.text); await load(); }), child: const Text('حساب ته ننوځه')),
        const SizedBox(height: 12),
        const Text('د ډرایور حساب د اډمین له تایید وروسته فعالېږي.', textAlign: TextAlign.center),
      ] else if (!riderReady) ...[
        if (needsApproval)
          RiderPhoneSetup(key: ValueKey(db.auth.currentUser!.id)),
        OutlinedButton.icon(
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('د ډرایور اجازه بیا وګوره'),
        ),
      ] else ...[
        MarketBanner(title: 'د سپارلو چارې', icon: Icons.delivery_dining,
          subtitle: 'روان فرمایشونه: ${jobs.length}     موجود: ${visible.length}'),
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Chip(
            avatar: Icon(
              isBusyOnDelivery
                  ? Icons.delivery_dining
                  : isOnline
                      ? Icons.circle
                      : Icons.circle_outlined,
              color: isBusyOnDelivery
                  ? Colors.orange
                  : isOnline
                      ? Colors.green
                      : Theme.of(context).colorScheme.outline,
              size: 16,
            ),
            label: Text(
              isBusyOnDelivery
                  ? 'په فرمایش بوخت'
                  : isOnline
                      ? 'آنلاین'
                      : 'افلاین',
            ),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.bolt_rounded),
            onPressed: busy || isOnline || isBusyOnDelivery
                ? null
                : () => run(() async {
                    await db.rpc('qm_rider_set_availability', params: {'p_is_available': true});
                    await load();
                  }),
            label: const Text('آنلاین شه'),
          ),
          OutlinedButton(
            onPressed: busy || !isOnline
                ? null
                : () => run(() async {
                    await db.rpc('qm_rider_set_availability', params: {'p_is_available': false});
                    await load();
                  }),
            child: const Text('افلاین شه'),
          ),
          IconButton(
            tooltip: 'تازه کړه',
            onPressed: busy ? null : refresh,
            icon: const Icon(Icons.refresh),
          ),
        ]),
        const SizedBox(height: 22),
        Text('زما روان فرمایشونه', style: Theme.of(context).textTheme.titleLarge),
        if (jobs.isEmpty) const ListTile(
          leading: Icon(Icons.inbox_outlined), title: Text('ستا په نوم روان فرمایش نشته.')),
        for (final job in jobs)
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(job['order_no'].toString(), textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                Chip(avatar: Icon(Icons.local_shipping_outlined, color: colors.primary, size: 18),
                  label: Text(job['delivery_status'] == 'assigned' ? 'د اخیستلو په انتظار' : 'په لاره کې')),
                Chip(label: Text('${job['cod_to_collect']} AFN', textDirection: TextDirection.ltr)),
              ]),
              if (job['delivery_status'] == 'picked_up')
                sharingPanel(job['delivery_id'].toString()),
              const Divider(height: 22),
              Text(job['buyer_name']?.toString() ?? '', style: Theme.of(context).textTheme.titleMedium),
              if ((job['buyer_phone'] ?? '').toString().isNotEmpty)
                Text(job['buyer_phone'].toString(), textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              Text([job['province'], job['district'], job['street']].whereType<String>().join('، ')),
              Wrap(children: [
                if ((job['buyer_phone'] ?? '').toString().isNotEmpty)
                  TextButton.icon(onPressed: busy ? null : () => run(() => callCustomer(job)),
                    icon: const Icon(Icons.phone_outlined), label: const Text('اړیکه')),
                if (job['lat'] != null && job['lng'] != null)
                  TextButton.icon(onPressed: busy ? null : () => run(() => navigate(job)),
                    icon: const Icon(Icons.navigation_outlined), label: const Text('لارښوونه')),
              ]),
              const SizedBox(height: 10),
              if (job['delivery_status'] == 'assigned')
                FilledButton.icon(icon: const Icon(Icons.inventory_2_outlined),
                  onPressed: busy ? null : () => run(() async {
                    await db.rpc('qm_rider_update_delivery', params: {'p_delivery_id': job['delivery_id'], 'p_new_status': 'picked_up'});
                    await load();
                  }), label: const Text('له دوکان څخه مې واخیست')),
              if (job['delivery_status'] == 'picked_up')
                FilledButton.icon(onPressed: busy ? null : () => completeWithOtp(job),
                  icon: const Icon(Icons.verified_user_outlined), label: const Text('OTP او پیسې تایید کړه')),
            ],
          ))),
        const SizedBox(height: 20),
        Text('موجود فرمایشونه', style: Theme.of(context).textTheme.titleLarge),
        if (visible.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(jobs.isNotEmpty ? 'د بل فرمایش تر منلو مخکې خپل روان فرمایش بشپړ کړه.' : 'اوس نوی فرمایش نشته.')),
        if (dismissed.isNotEmpty)
          TextButton(onPressed: busy ? null : () => setState(dismissed.clear), child: const Text('پټ شوي فرمایشونه وښیه')),
        for (final offer in visible)
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(offer['order_no'].toString(), textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.titleMedium),
              Text('${offer['district']} · د رسولو فیس ${offer['delivery_fee']} افغانۍ'),
              const SizedBox(height: 12),
              Wrap(spacing: 12, runSpacing: 8, children: [
                FilledButton(onPressed: busy ? null : () => run(() async {
                  await db.rpc('qm_rider_claim_job', params: {'p_order_id': offer['order_id']});
                  await load();
                }), child: const Text('فرمایش ومنه')),
                TextButton(onPressed: busy ? null : () => setState(() => dismissed.add(offer['order_id'].toString())),
                    child: const Text('پټ کړه')),
              ]),
            ],
          ))),

      ]
    ])));
  }
}

class RiderPhoneSetup extends StatefulWidget {
  const RiderPhoneSetup({super.key});

  @override
  State<RiderPhoneSetup> createState() => _RiderPhoneSetupState();
}

class _RiderPhoneSetupState extends State<RiderPhoneSetup> {
  final auth = Supabase.instance.client.auth;
  final phone = TextEditingController();
  final code = TextEditingController();
  String? sentTo;
  String? message;
  bool working = false;
  late final String accountId;
  late bool verified;

  @override
  void initState() {
    super.initState();
    final user = auth.currentUser!;
    accountId = user.id;
    verified = user.phoneConfirmedAt != null && (user.phone ?? '').isNotEmpty;
  }

  @override
  void dispose() {
    phone.dispose();
    code.dispose();
    super.dispose();
  }

  String digits(String value) {
    const eastern = '۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩';
    return value.replaceAllMapped(RegExp('[۰-۹٠-٩]'),
        (m) => (eastern.indexOf(m[0]!) % 10).toString());
  }

  Future<void> submit({bool resend = false}) async {
    if (working || auth.currentUser?.id != accountId) return;
    final sending = sentTo == null || resend;
    var number = sentTo ?? digits(phone.text).replaceAll(RegExp(r'[\s()-]'), '');
    if (number.startsWith('0093')) number = number.substring(2);
    if (number.startsWith('07')) number = '93${number.substring(1)}';
    if (number.startsWith('93')) number = '+$number';
    if (!RegExp(r'^\+937[0-9]{8}$').hasMatch(number)) {
      setState(() => message = 'د افغانستان شمېره داسې ولیکه 07XXXXXXXX');
      return;
    }
    final token = digits(code.text.trim());
    if (!sending && !RegExp(r'^[0-9]{4,10}$').hasMatch(token)) {
      setState(() => message = 'د SMS کوډ ولیکه.');
      return;
    }
    setState(() { working = true; message = null; });
    try {
      if (sending) {
        await auth.updateUser(UserAttributes(phone: number));
        if (!mounted || auth.currentUser?.id != accountId) return;
        code.clear();
        setState(() => sentTo = number);
      } else {
        await auth.verifyOTP(phone: number, token: token, type: OtpType.phoneChange);
        if (!mounted || auth.currentUser?.id != accountId) return;
        final user = (await auth.getUser()).user;
        if (!mounted) return;
        setState(() {
          verified = user?.id == accountId && user?.phoneConfirmedAt != null &&
              user?.phone?.replaceAll('+', '') == number.substring(1);
          if (!verified) message = 'شمېره لا نه ده تایید شوې. بیا هڅه وکړه.';
        });
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      final detail = e.message.toLowerCase();
      setState(() {
        if (e.statusCode == '429' || detail.contains('rate limit') || detail.contains('seconds')) {
          message = 'لږ انتظار وکړه او بیا هڅه وکړه.';
        } else if (detail.contains('disabled') || detail.contains('provider')) {
          message = 'د SMS خدمت ته لاسرسی نشته. له اډمین سره اړیکه ونیسه.';
        } else {
          message = sending
              ? 'کوډ ونه لېږل شو. شمېره او د SMS خدمت وګوره.'
              : 'کوډ تایید نه شو. کوډ وګوره یا نوی کوډ وغواړه.';
        }
      });
    } catch (_) {
      if (mounted) setState(() => message = 'اړیکه وګوره او بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Card(child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('د ډرایور حساب', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (verified)
            const Text('شمېره تایید شوې ده. د ډرایور د فعالولو لپاره د اډمین اجازه پکار ده.')
          else ...[
            const Text('د خپل اوسني حساب لپاره خپله د موبایل شمېره تایید کړه. وروسته اډمین د ډرایور اجازه درکوي.'),
            const SizedBox(height: 16),
            if (sentTo == null)
              TextField(
                controller: phone, keyboardType: TextInputType.phone,
                enabled: !working, textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'د موبایل شمېره',
                    hintText: '07XXXXXXXX', border: OutlineInputBorder()),
              )
            else ...[
              Text(sentTo!, textDirection: TextDirection.ltr),
              const SizedBox(height: 8),
              TextField(
                controller: code, keyboardType: TextInputType.number,
                enabled: !working, textDirection: TextDirection.ltr,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(labelText: 'د SMS کوډ',
                    border: OutlineInputBorder()),
              ),
            ],
            if (message != null)
              Text(message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
            if (working) const LinearProgressIndicator(),
            FilledButton(
              onPressed: working ? null : () => submit(),
              child: Text(sentTo == null ? 'د SMS کوډ راولېږه' : 'شمېره تایید کړه'),
            ),
            if (sentTo != null) ...[
              TextButton(onPressed: working ? null : () => submit(resend: true),
                  child: const Text('کوډ بیا راولېږه')),
              TextButton(onPressed: working ? null : () => setState(() {
                sentTo = null; message = null; code.clear();
              }), child: const Text('شمېره بدله کړه')),
            ],
          ],
        ]),
      )),
    );
  }
}
