import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qamvio_ui/operations.dart';
import 'package:flutter/services.dart' show SystemSound,SystemSoundType,HapticFeedback;
import 'rider_connection.dart';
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
class _RiderHomeState extends State<RiderHome> with WidgetsBindingObserver {
  final db = Supabase.instance.client;
  final email = TextEditingController(), password = TextEditingController();
  List<dynamic> jobs = [];
  List<dynamic> offers = [];
  bool busy = false;
  bool riderReady = false;
  bool needsApproval = false;
  bool isOnline = false;
  bool isBusyOnDelivery = false;
  late final dispatch = RiderLocationTracker(db, dispatch: true);
  late final tracker = RiderLocationTracker(db);
  StreamSubscription<AuthState>? sessionEvents;
  final signals=OrderSignals();
  static const secure=FlutterSecureStorage();
  String? lastRoute;
  Future<void> cacheRoute(String uid) async {
    try{
      final route=jobs.isEmpty?null:[jobs.first['order_no'],jobs.first['district'],jobs.first['street']].whereType<String>().join(' • ');
      await secure.write(key:'route_$uid',value:route==null?null:jsonEncode([DateTime.now().millisecondsSinceEpoch,route]));
    }catch(_){ /* A cache failure must not interrupt a delivery. */ }
  }
  Future<void> offlineRoute() async {
    final uid=db.auth.currentUser?.id;
    if(uid==null)return;
    try{
      final raw=await secure.read(key:'route_$uid');
      if(raw==null)return;
      final row=jsonDecode(raw) as List;
      final age=DateTime.now().millisecondsSinceEpoch-(row.first as int);
      if(mounted && connectionLost && db.auth.currentUser?.id==uid && age>=0 && age<3600000){
        setState(()=>lastRoute=row.last.toString());
      }
    }catch(_){ /* No readable cached route. */ }
  }
  Timer? polling;
  final dismissed = <String>{};
  String? error;
  bool connectionLost = false;
  int sessionVersion = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    dispatch.addListener(() { if (mounted) setState(() {}); });
    tracker.addListener(() { if (mounted) setState(() {}); });
    signals.listen('rider',poll);
    sessionEvents = db.auth.onAuthStateChange.listen((event) {
      if(mounted)signals.listen('rider',poll);
      if (mounted && event.session == null) {
        lastRoute=null;
        sessionVersion++;
        tracker.stop();
        dispatch.stop();
        setState(() {
          connectionLost = false;
          error = null;
          riderReady = needsApproval = isOnline = isBusyOnDelivery = false;
          jobs = [];
          offers = [];
          dismissed.clear();
        });
      }
    });
    if (db.auth.currentSession != null) refresh();
    polling = Timer.periodic(const Duration(seconds: 30), (_) {
      poll();
    });
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    signals.dispose();
    polling?.cancel();
    sessionEvents?.cancel();
    dispatch.dispose();
    tracker.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void poll() {
    if (mounted && shouldRefreshRider(
      signedIn: db.auth.currentSession != null,
      busy: busy,
      awaitingApproval: needsApproval,
    )) unawaited(refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) poll();
  }

  void showConnectionIssue() {
    offlineRoute();
    if (!mounted) return;
    setState(() {
      connectionLost = db.auth.currentSession != null;
      error = connectionLost
          ? 'اړیکه پرې شوه. معلومات ښايي زاړه وي. اپ په خپله بیا هڅه کوي.'
          : 'اړیکه پرې شوه. انټرنېټ وګوره او بیا هڅه وکړه.';
    });
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await action();
    } on RiderSessionChanged {
      return;
    } on PostgrestException catch (e) {
      if (isConnectionFailure(e)) {
        showConnectionIssue();
      } else if (mounted && e.message.toLowerCase().contains('not assigned to this rider')) {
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
      if (isConnectionFailure(e)) {
        showConnectionIssue();
      } else if (mounted) {
        setState(() => error = e is StateError ? e.message : 'عملیات بشپړ نه شول. معلومات تازه کړه او بیا هڅه وکړه.');
      }
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> load() async {
    // An admin can read all order details. Check rider eligibility first.
    try {
      final uid = db.auth.currentUser?.id;
      if (uid == null) return;
      final version = sessionVersion;
      Future<T> read<T>(Future<T> Function() request) => riderRead<T>(request,
        sessionCurrent: () => mounted && sessionVersion == version && db.auth.currentUser?.id == uid);
      // Refresh presence before loading offers so a returning online Rider
      // can re-establish a fresh heartbeat after reopening the app.
      await read(() => db.rpc('qm_rider_heartbeat'));
      final presenceResult = await read(() => db.rpc('qm_rider_get_presence'));
      final presence = Map<String, dynamic>.from(presenceResult as Map);
      final available = await read(() => db.rpc('qm_rider_available_jobs'));
      final admin = await read(() => db.rpc('qm_is_admin'));
      if (admin is! bool) throw StateError('د حساب اجازه معلومه نه شوه.');
      final allowed = admin
          ? await assignedIds(uid, (status, offset) async {
              final page = await read(() => db.rpc('qm_admin_list_deliveries', params: {
                'p_status': status, 'p_limit': 100, 'p_offset': offset,
              }).select('delivery_id,rider_id'));
              return page;
            })
          : null;
      final List<dynamic> result;
      if (allowed == null) {
        result = await read(() => db.rpc('qm_rider_order_details_v2')) as List;
      } else if (allowed.isEmpty) {
        result = [];
      } else {
        result = await read(() => db.rpc('qm_rider_order_details_v2')
            .inFilter('delivery_id', allowed.toList())) as List;
      }
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() {
        connectionLost = false;
        riderReady = true;
        needsApproval = false;
        isOnline = presence['is_available'] == true;
        isBusyOnDelivery = presence['has_active_delivery'] == true;
        jobs = activeJobs(result, allowed);
        final fresh=List<dynamic>.from(available as List);
        if(fresh.any((o)=>!offers.any((old)=>old['order_id']==o['order_id']))){
          SystemSound.play(SystemSoundType.alert);
          HapticFeedback.heavyImpact();
        }
        offers=fresh;
      });
      lastRoute=null;
      await cacheRoute(uid);
      if(!mounted || db.auth.currentUser?.id!=uid)return;
      if (!isOnline && !isBusyOnDelivery) await dispatch.stop();
      if (!jobs.any((j) => j['delivery_status'] == 'picked_up' &&
          j['delivery_id'] == tracker.deliveryId)) await tracker.stop();
    } on PostgrestException catch (e) {
      if (isConnectionFailure(e)) rethrow;
      if (!mounted) return;
      setState(() {
        connectionLost = false;
        riderReady = false;
        isOnline = false;
        isBusyOnDelivery = false;
        jobs = [];
        offers = [];
        needsApproval = e.message.contains('Active rider account required') ||
            e.message.contains('Rider profile not found');
      });
      await tracker.stop();
      await dispatch.stop();
      if (!needsApproval) rethrow;
    }
  }
  Future<void> shareWithAdmin() async {
    final consent = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('له اډمین سره ژوندی موقعیت شریکوې؟'),
      content: const Text('د نږدې فرمایش موندلو لپاره اډمین ستا وروستی موقعیت ویني، حتی که بل اپ پرانیزې. آفلاین کېدو یا د تڼۍ په بندولو سره شریکول بندېږي. زوړ موقعیت تر یوې دقیقې وروسته پټېږي.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('نه')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('هو، شریک یې کړه')),
      ],
    ));
    if (mounted && consent == true && (isOnline || isBusyOnDelivery)) {
      await dispatch.start(db.auth.currentUser!.id);
    }
  }

  Widget dispatchPanel() {
    final state = dispatch.state;
    return Card(child: Column(children: [
      SwitchListTile(
        secondary: const Icon(Icons.gps_fixed),
        title: const Text('د اډمین لپاره ژوندی GPS'),
        subtitle: Text(switch (state) {
          TrackingState.active => 'موقعیت سرور ته ورسېد • ±${dispatch.accuracy?.ceil()} متره • ${TimeOfDay.fromDateTime(dispatch.lastSent!).format(context)}',
          TrackingState.connecting => 'د دقیق GPS په تمه یو. دقیق موقعیت فعال وساته.',
          TrackingState.needsPermission => 'د دقیق موقعیت اجازه ورکړه',
          TrackingState.serviceDisabled => 'د موبایل GPS فعال کړه',
          TrackingState.failed => dispatch.noSignal
              ? 'تر ۲۵ مترو پورې دقیق GPS ترلاسه نه شو. پرانیستي ځای ته لاړ شه او د دقیق موقعیت اجازه وګوره. بیا هڅه روانه ده.'
              : 'موقعیت سرور ته ونه رسېد. انټرنېټ وګوره. بیا هڅه روانه ده.',
          TrackingState.off => isOnline || isBusyOnDelivery ? 'شریکول اختیاري دي' : 'لومړی آنلاین شه',
        }),
        value: dispatch.deliveryId != null,
        onChanged: busy || !(isOnline || isBusyOnDelivery) ? null :
          (v) => run(v ? shareWithAdmin : dispatch.stop),
      ),
      if (state == TrackingState.active && dispatch.confirmed != null)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: SelectableText(
          '${dispatch.confirmed!.latitude.toStringAsFixed(5)}, ${dispatch.confirmed!.longitude.toStringAsFixed(5)}',
          textDirection: TextDirection.ltr)),
      if ([TrackingState.needsPermission,TrackingState.serviceDisabled,TrackingState.failed].contains(state))
        Wrap(children: [
          TextButton(onPressed: dispatch.openSettings, child: const Text('تنظیمات')),
          TextButton(onPressed: busy ? null : () => run(() => dispatch.start(db.auth.currentUser!.id)), child: const Text('بیا هڅه')),
        ]),
    ]));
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
    return Scaffold(appBar: AppBar(title: const MarketTitle(bool.fromEnvironment('RIDER_PARALLEL') ? 'RIDER 2' : 'RIDER', logo: 'assets/qamvio_rider.webp'), actions: [
      const AppearanceButton(),
      if (signedIn) IconButton(tooltip: 'خبرتیاوې', icon: const Icon(Icons.notifications_outlined),
        onPressed: () async {
          final inbox = db.from('notifications').select('title,body,created_at')
              .eq('user_id', db.auth.currentUser!.id).order('created_at', ascending: false).limit(60);
          await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
            title: const Text('خبرتیاوې'),
            content: SizedBox(width: 400, height: 380, child: FutureBuilder<List<Map<String,dynamic>>>(
              future: inbox, builder: (_, snap) {
                if (snap.hasError) return const Text('خبرتیاوې ترلاسه نه شوې');
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                if (snap.data!.isEmpty) return const Text('خبرتیا نشته');
                return ListView(children: [
                  for (final row in snap.data!) ListTile(title: Text(row['title']), subtitle: Text(row['body'])),
                ]);
              })),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('بېرته'))],
          ));
        }),
      if (signedIn) IconButton(onPressed: busy ? null : () => run(() async { await dispatch.stop(); await tracker.stop(); try{await secure.delete(key:'route_${db.auth.currentUser?.id}');}catch(_){}
        await db.auth.signOut(scope: SignOutScope.local); riderReady = false; needsApproval = false; jobs = []; offers = []; dismissed.clear(); }), icon: const Icon(Icons.logout))
    ]), body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      if(connectionLost && lastRoute!=null && jobs.isEmpty)
        ListTile(title:const Text('پخوانۍ پته • تر تازه کېدو مخکې سپارنه مه کوه'),subtitle:Text(lastRoute!)),
      if (busy) const LinearProgressIndicator(),
      if (connectionLost)
        Card(child: ListTile(
          leading: const Icon(Icons.wifi_off),
          title: Text(busy ? 'اړیکه بیا کتل کېږي…' : error ?? 'معلومات تازه کړه.'),
          subtitle: const Text('انټرنېټ وګوره. که VPN فعال وي، بله شبکه هم وازمویه.'),
          trailing: IconButton(tooltip: 'بیا هڅه', onPressed: busy ? null : refresh,
            icon: const Icon(Icons.refresh)),
        ))
      else if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (!signedIn) ...[
        const MarketBanner(logo: 'assets/qamvio_rider.webp', title: 'د ډرایور حساب', subtitle: 'خپل فرمایشونه او د سپارلو معلومات دلته وګوره.', icon: Icons.delivery_dining),
        const SizedBox(height: 24),
        TextField(controller: email, textDirection: TextDirection.ltr, keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'ایمیل', prefixIcon: Icon(Icons.mail_outline))),
        const SizedBox(height: 14),
        TextField(controller: password, textDirection: TextDirection.ltr, obscureText: true,
            decoration: const InputDecoration(labelText: 'پاسورډ', prefixIcon: Icon(Icons.lock_outline))),
        const SizedBox(height: 20),
        FilledButton(onPressed: busy ? null : () => run(() async { await db.auth.signInWithPassword(email: email.text.trim(), password: password.text); await load(); }), child: const Text('حساب ته ننوځه')),
        const SizedBox(height: 12),
        const Text('د QAMVIO Market ایمیل او پاسورډ وکاروه. که حساب نه لرې، لومړی یې په Market کې جوړ کړه.', textAlign: TextAlign.center),
      ] else if (!riderReady) ...[
        if (needsApproval)
          RiderApplication(key: ValueKey(db.auth.currentUser!.id), refresh: refresh),
        OutlinedButton.icon(
          onPressed: busy ? null : refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('د ډرایور اجازه بیا وګوره'),
        ),
      ] else ...[
        dispatchPanel(),
        OperationsCard('rider','زما نغدې پیسې',key:ValueKey(db.auth.currentUser!.id)),
        MarketBanner(logo: 'assets/qamvio_rider.webp', title: 'د سپارلو چارې', icon: Icons.delivery_dining,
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
                    if (mounted && isOnline) await shareWithAdmin();
                  }),
            label: const Text('آنلاین شه'),
          ),
          OutlinedButton(
            onPressed: busy || !isOnline
                ? null
                : () => run(() async {
                    await dispatch.stop();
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
                if(job['delivery_status']=='assigned')
                  TextButton.icon(onPressed:busy?null:()=>run(()async{
                    final shop=await marketOps('route',job['delivery_id']);
                    if(shop==null || shop['lat']==null || shop['lng']==null)throw StateError('د دوکان ځای ثبت شوی نه دی.');
                    await navigate(shop);
                  }),icon:const Icon(Icons.storefront),label:const Text('دوکان ته لار')),
                TextButton.icon(onPressed:busy?null:()=>reportProblem(context,job['order_id'],rider:true),
                  icon:const Icon(Icons.report_outlined),label:const Text('د سپارلو ستونزه')),
                if (job['lat'] != null && job['lng'] != null)
                  TextButton.icon(onPressed: busy ? null : () => run(() => navigate(job)),
                    icon: const Icon(Icons.navigation_outlined), label: const Text('پېرودونکي ته لار')),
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

class RiderApplication extends StatefulWidget {
  const RiderApplication({super.key, required this.refresh});
  final Future<void> Function() refresh;
  @override
  State<RiderApplication> createState() => _RiderApplicationState();
}

class _RiderApplicationState extends State<RiderApplication> {
  final phone = TextEditingController();
  Map<String, dynamic>? info;
  String? zone, message;
  bool working = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    request();
  }

  @override
  void dispose() {
    timer?.cancel();
    phone.dispose();
    super.dispose();
  }

  String digits(String value) {
    const eastern = '۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩';
    return value.replaceAllMapped(RegExp('[۰-۹٠-٩]'),
        (m) => (eastern.indexOf(m[0]!) % 10).toString());
  }

  Future<void> request({bool submit = false}) async {
    if (working) return;
    final params = <String, dynamic>{};
    if (submit) {
      var number = digits(phone.text).replaceAll(RegExp(r'[\s()-]'), '');
      if (number.startsWith('0093')) number = number.substring(2);
      if (number.startsWith('07')) number = '93${number.substring(1)}';
      if (number.startsWith('93')) number = '+$number';
      if (!RegExp(r'^\+937[0-9]{8}$').hasMatch(number) || zone == null) {
        setState(() => message = 'سمه شمېره ولیکه او سیمه وټاکه.');
        return;
      }
      params.addAll({'p_phone': number, 'p_zone': zone});
    }
    setState(() { working = true; message = null; });
    try {
      final result = await Supabase.instance.client.rpc('qm_rider_application', params: params);
      if (!mounted) return;
      info = Map<String, dynamic>.from(result as Map);
      final zones = info!['zones'] as List;
      if (!zones.any((z) => z['id'] == zone)) {
        zone = zones.length == 1 ? zones.first['id'] as String : null;
      }
      if (phone.text.isEmpty) phone.text = info!['phone'] ?? '';
      if (info!['status'] == 'approved') await widget.refresh();
    } on PostgrestException catch (e) {
      message = e.message.contains('Confirm email') ? 'لومړی خپل ایمیل تایید کړه.' : 'غوښتنه ونه ارزول شوه. بیا هڅه وکړه.';
    } catch (_) {
      message = 'انټرنېټ وګوره او بیا هڅه وکړه.';
    } finally {
      if (mounted) {
        timer?.cancel();
        if (info?['status'] == 'pending') {
          timer = Timer(const Duration(seconds: 30), () => request());
        }
        setState(() => working = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = info?['status'];
    final zones = info?['zones'] as List? ?? [];
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('د ډرایور غوښتنه', style: Theme.of(context).textTheme.titleLarge),
        if (info != null) Text(info!['email'], textDirection: TextDirection.ltr),
        if (status == 'pending') ...[
          Text(info!['phone'], textDirection: TextDirection.ltr),
          const Text('غوښتنه اډمین ته ورسېده. د تایید په انتظار کې ده.'),
        ] else if (status == 'approved')
          const Text('غوښتنه تایید شوې ده. د ډرایور اجازه بیا وګوره.')
        else if (info != null) ...[
          if (status == 'denied') const Text('غوښتنه رد شوه. معلومات سم کړه او بیا یې واستوه.'),
          const Text('اډمین به ستا ایمیل، شمېره او سیمه وګوري. د SMS کوډ ته اړتیا نشته.'),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr, enabled: !working,
            decoration: const InputDecoration(labelText: 'د موبایل شمېره', hintText: '07XXXXXXXX')),
          const SizedBox(height: 12),
          if (zones.isEmpty) const Text('فعاله سیمه نشته. له اډمین سره اړیکه ونیسه.')
          else DropdownButtonFormField<String>(initialValue: zone, isExpanded: true,
            decoration: const InputDecoration(labelText: 'د رسولو سیمه'),
            items: [for (final z in zones) DropdownMenuItem<String>(value: z['id'], child: Text(z['name']))],
            onChanged: working ? null : (v) => setState(() => zone = v)),
          FilledButton(onPressed: working || zone == null ? null : () => request(submit: true),
            child: const Text('اډمین ته غوښتنه ولېږه')),
        ],
        if (working) const LinearProgressIndicator(),
        if (message != null) Text(message!),
        if (message != null || status == 'pending' || zones.isEmpty)
          TextButton(onPressed: working ? null : () => request(), child: const Text('حالت تازه کړه')),
      ])));
  }
}
