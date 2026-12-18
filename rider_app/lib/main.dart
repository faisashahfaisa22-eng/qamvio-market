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
  Timer? polling;
  final dismissed = <String>{};
  String? error;
  @override
  void initState() { super.initState(); if (db.auth.currentSession != null) refresh(); polling = Timer.periodic(const Duration(seconds: 20), (_) { if (mounted && db.auth.currentSession != null && !busy) refresh(); }); }
  @override
  void dispose() { polling?.cancel(); email.dispose(); password.dispose(); super.dispose(); }
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try { await action(); } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> load() async {
    final result = await db.rpc('qm_rider_order_details_v2');
    if (mounted) setState(() => jobs = List<dynamic>.from(result as List));
    final available = await db.rpc('qm_rider_available_jobs');
    if (mounted) setState(() => offers = List<dynamic>.from(available as List));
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
      if (signedIn) IconButton(onPressed: busy ? null : () => run(() async { await db.auth.signOut(); jobs = []; offers = []; dismissed.clear(); }), icon: const Icon(Icons.logout))
    ]), body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (!signedIn) ...[
        TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
        TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
        FilledButton(onPressed: busy ? null : () => run(() async { await db.auth.signInWithPassword(email: email.text.trim(), password: password.text); await load(); }), child: const Text('Login')),
        const Text('An administrator must approve your rider account.'),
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
        for (final job in jobs) Card(child: Column(children: [ListTile(title: Text('Order ${job['order_no']}'), subtitle: Text([job['delivery_status'], job['buyer_name'], job['buyer_phone'], job['province'], job['district'], job['street']].where((v) => v != null).join('\n')), trailing: job['delivery_status'] == 'assigned' && job['cod_to_collect'] == 0 ? FilledButton(onPressed: busy ? null : () => run(() async { await db.rpc('qm_rider_update_delivery', params: {'p_delivery_id': job['delivery_id'], 'p_new_status': 'picked_up'}); await load(); }), child: const Text('Picked up')) : null), if ((job['buyer_phone'] ?? '').toString().isNotEmpty) TextButton.icon(onPressed: busy ? null : () => run(() => callCustomer(job)), icon: const Icon(Icons.phone), label: const Text('Call customer')), if (job['lat'] != null && job['lng'] != null) TextButton.icon(onPressed: busy ? null : () => run(() => navigate(job)), icon: const Icon(Icons.navigation), label: const Text('Navigate to customer')), if (job['delivery_status'] == 'picked_up') Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: busy ? null : () => completeWithOtp(job), icon: const Icon(Icons.verified_user), label: const Text('Verify customer OTP and complete delivery'))))])),
      ]
    ])));
  }
}
