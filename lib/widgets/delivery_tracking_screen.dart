import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Buyer-side live tracking. The server only returns the rider's position for
/// the buyer who owns the order, while the order is out for delivery.
class DeliveryTrackingScreen extends StatefulWidget {
  const DeliveryTrackingScreen({
    super.key,
    required this.deliveryId,
    this.destinationLat,
    this.destinationLng,
  });

  final String deliveryId;
  final double? destinationLat;
  final double? destinationLng;

  @override
  State<DeliveryTrackingScreen> createState() => _DeliveryTrackingScreenState();
}

double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

String formatDistance(double meters) =>
    meters < 1000 ? '${meters.round()} متره' : '${(meters / 1000).toStringAsFixed(1)} کیلومتره';

class _DeliveryTrackingScreenState extends State<DeliveryTrackingScreen> {
  final db = Supabase.instance.client;
  Timer? timer;
  Map<String, dynamic>? data;
  String? error;
  bool fetching = false;

  @override
  void initState() {
    super.initState();
    fetch();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => fetch());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> fetch() async {
    if (fetching) return;
    fetching = true;
    try {
      final r = await db.rpc('qm_buyer_get_rider_location',
          params: {'p_delivery_id': widget.deliveryId}).timeout(const Duration(seconds: 12));
      if (!mounted) return;
      setState(() {
        data = Map<String, dynamic>.from(r as Map);
        error = null;
        if (data?['status'] == 'not_available') timer?.cancel();
      });
    } on PostgrestException {
      if (mounted) setState(() { data = null; error = 'موقعیت اوس نشته.'; });
    } catch (_) {
      if (mounted) setState(() { data = null; error = 'اړیکه وګوره او بیا هڅه وکړه.'; });
    } finally {
      fetching = false;
    }
  }

  Future<void> openInMaps(double lat, double lng) async {
    final uri = Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '$lat,$lng'});
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('نقشه خلاصه نه شوه.')));
  }

  @override
  Widget build(BuildContext context) {
    final status = data?['status']?.toString();
    final lat = (data?['lat'] as num?)?.toDouble();
    final lng = (data?['lng'] as num?)?.toDouble();
    final age = (data?['age_seconds'] as num?)?.toInt();
    final hasDest = widget.destinationLat != null && widget.destinationLng != null;

    String title;
    String subtitle = '';
    IconData icon = Icons.delivery_dining;
    switch (status) {
      case 'live':
        title = 'رایډر په لاره کې دی';
        if (lat != null && lng != null && hasDest) {
          final minutes=(distanceMeters(lat,lng,widget.destinationLat!,widget.destinationLng!)/250).ceil()+3;
          subtitle = 'اټکل شاوخوا $minutes دقیقې • ستا له پتې ${formatDistance(distanceMeters(lat, lng, widget.destinationLat!, widget.destinationLng!))} لرې دی';
        }
      case 'stale':
        title = 'د رایډر موقعیت ډېر وخت وروسته تازه شو';
        subtitle = 'وروستی موقعیت ${age ?? 0} ثانیې مخکې و. ښايي انټرنېټ یا GPS ضعیف وي.';
        icon = Icons.signal_wifi_statusbar_connected_no_internet_4;
      case 'waiting':
        title = 'د رایډر د موقعیت په انتظار یو';
        subtitle = 'رایډر لا موقعیت نه دی شریک کړی.';
        icon = Icons.hourglass_empty;
      case 'not_available':
        title = 'ژوندۍ څارنه اوس نشته';
        subtitle = 'څارنه یوازې هغه وخت فعاله وي چې فرمایش په لاره کې وي.';
        icon = Icons.location_off_outlined;
      default:
        title = error ?? 'تازه کېږي...';
        icon = error == null ? Icons.sync : Icons.error_outline;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('د رایډر څارنه')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                Icon(icon, size: 56),
                const SizedBox(height: 12),
                Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(subtitle, textAlign: TextAlign.center),
                ],
                if ((status == 'live' || status == 'stale') && age != null) ...[
                  const SizedBox(height: 8),
                  Text('وروستی تازه کېدل: $age ثانیې مخکې',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 12),
          if (lat != null && lng != null && (status == 'live' || status == 'stale'))
            FilledButton.icon(
              onPressed: () => openInMaps(lat, lng),
              icon: const Icon(Icons.map_outlined),
              label: const Text('د رایډر موقعیت په نقشه کې وګوره'),
            ),
          const SizedBox(height: 8),
          const Text(
            'د رایډر موقعیت یوازې ستا لپاره، د همدې فرمایش د رسولو پر مهال ښودل کېږي، او وروسته له سپارلو پاک کېږي.',
            textAlign: TextAlign.center,
          ),
        ]),
      ),
    );
  }
}
