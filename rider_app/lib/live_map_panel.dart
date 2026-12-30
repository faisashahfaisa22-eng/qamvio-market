import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Rider-side preview of the same live GPS fix shared with QAMVIO Admin.
/// This widget only displays a confirmed device fix; it never invents a point.
class RiderLiveMapPanel extends StatelessWidget {
  const RiderLiveMapPanel({super.key, required this.position, required this.sharing});

  final Position? position;
  final bool sharing;

  @override
  Widget build(BuildContext context) {
    final fix = position;
    if (!sharing || fix == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.location_searching),
          title: const Text('ژوندۍ نقشه'),
          subtitle: Text(sharing
              ? 'دقیق GPS لا نه دی ترلاسه شوی. د موقعیت سیګنال ته انتظار وباسه.'
              : 'کله چې د اډمین لپاره GPS شریکول فعال کړې، ستا حقیقي موقعیت به دلته ښکاره شي.'),
        ),
      );
    }

    final point = LatLng(fix.latitude, fix.longitude);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                const Icon(Icons.my_location, color: Colors.green),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('ستا ژوندی موقعیت', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text('±${fix.accuracy.ceil()} m', textDirection: TextDirection.ltr),
              ],
            ),
          ),
          SizedBox(
            height: 230,
            child: FlutterMap(
              options: MapOptions(initialCenter: point, initialZoom: 16, maxZoom: 18),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.qamvio.qamvio_rider',
                  maxNativeZoom: 18,
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 54,
                      height: 54,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.green.shade700,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
                        ),
                        child: const Icon(Icons.delivery_dining, color: Colors.white, size: 29),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)}  •  ${TimeOfDay.fromDateTime(fix.timestamp).format(context)}',
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
            ),
          ),
        ],
      ),
    );
  }
}
