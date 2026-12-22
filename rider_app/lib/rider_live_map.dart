import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Live map for the signed-in rider. It only renders a real GPS fix supplied
/// by RiderLocationTracker; it never invents or falls back to a sample location.
class RiderLiveMap extends StatefulWidget {
  const RiderLiveMap({
    super.key,
    required this.position,
    required this.isSharing,
    required this.status,
    this.lastUpdated,
  });

  final Position? position;
  final bool isSharing;
  final String status;
  final DateTime? lastUpdated;

  @override
  State<RiderLiveMap> createState() => _RiderLiveMapState();
}

class _RiderLiveMapState extends State<RiderLiveMap> {
  final MapController _mapController = MapController();
  bool _mapReady = false;

  LatLng? _point(Position? p) =>
      p == null ? null : LatLng(p.latitude, p.longitude);

  @override
  void didUpdateWidget(covariant RiderLiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _point(widget.position);
    final previous = _point(oldWidget.position);
    if (_mapReady && next != null &&
        (previous == null ||
            (next.latitude - previous.latitude).abs() > 0.00005 ||
            (next.longitude - previous.longitude).abs() > 0.00005)) {
      _mapController.move(next, 16);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.position;
    final point = _point(p);
    final speed = p != null && p.speed.isFinite && p.speed > 0
        ? (p.speed * 3.6).round()
        : 0;
    final theme = Theme.of(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
            child: Row(
              children: [
                const Icon(Icons.map_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('ژوندۍ نقشه', style: theme.textTheme.titleMedium),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.isSharing
                        ? Colors.green.withValues(alpha: .12)
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Text(
                      widget.isSharing ? 'LIVE' : 'GPS بند دی',
                      style: TextStyle(
                        color: widget.isSharing ? Colors.green.shade700 : null,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 260,
            child: point == null
                ? ColoredBox(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.location_searching,
                                size: 42, color: theme.colorScheme.primary),
                            const SizedBox(height: 10),
                            Text(
                              widget.status,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: point,
                          initialZoom: 16,
                          minZoom: 3,
                          maxZoom: 19,
                          onMapReady: () => _mapReady = true,
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.qamvio.rider',
                          ),
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: point,
                                width: 58,
                                height: 58,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.green,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 4),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Colors.black26,
                                        blurRadius: 8,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.delivery_dining,
                                    color: Colors.white,
                                    size: 30,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          RichAttributionWidget(
                            attributions: [
                              TextSourceAttribution('© OpenStreetMap contributors'),
                            ],
                          ),
                        ],
                      ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: FloatingActionButton.small(
                          heroTag: 'rider-map-recenter',
                          tooltip: 'زما موقعیت',
                          onPressed: () => _mapController.move(point, 16),
                          child: const Icon(Icons.my_location),
                        ),
                      ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _MapMetric(
                  icon: Icons.speed,
                  label: 'سرعت',
                  value: p == null ? '—' : '$speed km/h',
                ),
                _MapMetric(
                  icon: Icons.gps_fixed,
                  label: 'دقت',
                  value: p == null ? '—' : '±${p.accuracy.ceil()} m',
                ),
                _MapMetric(
                  icon: Icons.update,
                  label: 'تازه شوی',
                  value: widget.lastUpdated == null
                      ? '—'
                      : TimeOfDay.fromDateTime(widget.lastUpdated!).format(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MapMetric extends StatelessWidget {
  const _MapMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 5),
          Text('$label: ', style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          )),
        ],
      );
}
