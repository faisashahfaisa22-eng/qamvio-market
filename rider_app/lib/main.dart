import 'dart:async';
import 'app_config.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabasePublishableKey);
  runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(colorSchemeSeed: const Color(0xff176b52), useMaterial3: true), home: const RiderHome()));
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
  Timer? polling;
  final dismissed = <String>{};
  String? error;
  @override
  void initState() { super.initState(); if (db.auth.currentSession != null) refresh(); polling = Timer.periodic(const Duration(seconds: 20), (_) { if (mounted && db.auth.currentSession != null && !busy && !needsApproval) refresh(); }); }
  @override
  void dispose() { polling?.cancel(); email.dispose(); password.dispose(); super.dispose(); }
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try { await action(); } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> load() async {
    // An admin can read all order details. Check rider eligibility first.
    try {
      final available = await db.rpc('qm_rider_available_jobs');
      final result = await db.rpc('qm_rider_order_details_v2');
      if (!mounted) return;
      setState(() {
        riderReady = true;
        needsApproval = false;
        jobs = List<dynamic>.from(result as List);
        offers = List<dynamic>.from(available as List);
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        riderReady = false;
        jobs = [];
        offers = [];
        needsApproval = e.message.contains('Active rider account required') ||
            e.message.contains('Rider profile not found');
      });
      if (!needsApproval) rethrow;
    }
  }
  Future<void> refresh() => run(load);
  Future<void> completeWithOtp(dynamic job) async {
    final controller = TextEditingController();
    final otp = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('د مشتری OTP تایید'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          decoration: const InputDecoration(labelText: 'شپږ عددي OTP'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بېرته')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('تایید او سپارل')),
        ],
      ),
    );
    controller.dispose();
    if (otp == null || otp.isEmpty || !mounted) return;
    final deliveryId = job['delivery_id']?.toString();
    final expectedCod = int.tryParse(job['cod_to_collect']?.toString() ?? '');
    if (deliveryId == null || expectedCod == null) {
      throw StateError('د فرمایش یا COD معلومات نشته.');
    }
    final codController = TextEditingController(text: expectedCod.toString());
    final codText = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('د نغدو پیسو تایید'),
        content: TextField(
          controller: codController,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'واقعاً ترلاسه شوې پیسې',
            helperText: 'تمه شوې اندازه: $expectedCod',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بېرته')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, codController.text.trim()),
              child: const Text('پیسې تایید کړه')),
        ],
      ),
    );
    codController.dispose();
    final cod = int.tryParse(codText ?? '');
    if (cod == null || cod < 0 || !mounted) return;
    await run(() async {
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
    return Scaffold(appBar: AppBar(title: const Text('QAMVIO RIDER'), actions: [
      if (signedIn) IconButton(onPressed: busy ? null : () => run(() async { await db.auth.signOut(); riderReady = false; needsApproval = false; jobs = []; offers = []; dismissed.clear(); }), icon: const Icon(Icons.logout))
    ]), body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (!signedIn) ...[
        TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
        TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
        FilledButton(onPressed: busy ? null : () => run(() async { await db.auth.signInWithPassword(email: email.text.trim(), password: password.text); await load(); }), child: const Text('Login')),
        const Text('An administrator must approve your rider account.'),
      ] else if (!riderReady) ...[
        if (needsApproval)
          RiderPhoneSetup(key: ValueKey(db.auth.currentUser!.id)),
        OutlinedButton.icon(
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('د ډرایور اجازه بیا وګوره'),
        ),
      ] else ...[
        Wrap(spacing: 8, children: [
          FilledButton(onPressed: busy ? null : () => run(() async { await db.rpc('qm_rider_set_availability', params: {'p_is_available': true}); await load(); }), child: const Text('Go online')),
          OutlinedButton(onPressed: busy ? null : () => run(() async { await db.rpc('qm_rider_set_availability', params: {'p_is_available': false}); await load(); }), child: const Text('Go offline')),
          IconButton(onPressed: busy ? null : refresh, icon: const Icon(Icons.refresh)),
        ]),
        const Text('Available deliveries', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        for (final offer in offers.where((o) => !dismissed.contains(o['order_id'].toString()))) Card(child: ListTile(title: Text('Order ${offer['order_no']}'), subtitle: Text('${offer['district']} · ${offer['delivery_fee']} AFN delivery fee'), trailing: Wrap(spacing: 4, children: [IconButton(tooltip: 'Dismiss', onPressed: busy ? null : () => setState(() => dismissed.add(offer['order_id'].toString())), icon: const Icon(Icons.close)), FilledButton(onPressed: busy ? null : () => run(() async { await db.rpc('qm_rider_claim_job', params: {'p_order_id': offer['order_id']}); await load(); }), child: const Text('Accept'))]))),
        const Text('Assigned deliveries', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        if (jobs.isEmpty) const Text('No assigned deliveries'),
        for (final job in jobs) Card(child: Column(children: [ListTile(title: Text('Order ${job['order_no']}'), subtitle: Text([job['delivery_status'], job['buyer_name'], job['buyer_phone'], job['province'], job['district'], job['street']].where((v) => v != null).join('\n')), trailing: job['delivery_status'] == 'assigned' ? FilledButton(onPressed: busy ? null : () => run(() async { await db.rpc('qm_rider_update_delivery', params: {'p_delivery_id': job['delivery_id'], 'p_new_status': 'picked_up'}); await load(); }), child: const Text('Picked up')) : null), if ((job['buyer_phone'] ?? '').toString().isNotEmpty) TextButton.icon(onPressed: busy ? null : () => run(() => callCustomer(job)), icon: const Icon(Icons.phone), label: const Text('Call customer')), if (job['lat'] != null && job['lng'] != null) TextButton.icon(onPressed: busy ? null : () => run(() => navigate(job)), icon: const Icon(Icons.navigation), label: const Text('Navigate to customer')), if (job['delivery_status'] == 'picked_up') Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: busy ? null : () => completeWithOtp(job), icon: const Icon(Icons.verified_user), label: const Text('Verify customer OTP and complete delivery'))))])),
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
