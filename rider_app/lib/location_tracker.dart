import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum TrackingState { off, connecting, failed, active, needsPermission, serviceDisabled }

/// Separate explicit opt-ins for the dispatcher and the active order buyer.
class RiderLocationTracker extends ChangeNotifier {
  RiderLocationTracker(this._db, {this.dispatch = false});
  final bool dispatch;

  final SupabaseClient _db;
  StreamSubscription<Position>? _sub;
  String? _deliveryId;
  int _generation = 0;
  String? get deliveryId => _deliveryId;
  TrackingState state = TrackingState.off;

  Future<void> start(String id) async {
    final token = ++_generation;
    final old = _sub;
    _sub = null;
    _deliveryId = id;
    _set(TrackingState.connecting);
    try {
      await old?.cancel();
      if (token != _generation) return;
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (token != _generation) return;
      if (!enabled) {
        _set(TrackingState.serviceDisabled);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (token != _generation) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (token != _generation) return;
      if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) {
        _set(TrackingState.needsPermission);
        return;
      }
      var sending = false;
      var last = DateTime.fromMillisecondsSinceEpoch(0);
      final settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 12),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'QAMVIO RIDER',
          notificationText: 'د موقعیت شریکول فعال دي. د بندولو لپاره اپ خلاص کړه.',
          enableWakeLock: true,
        ),
      );
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) async {
          final now = DateTime.now();
          if (token != _generation || sending || now.difference(last).inSeconds < 5 ||
              now.difference(p.timestamp).inSeconds > 60) return;
          sending = true;
          last = now;
          try {
            if (dispatch) {
              if (_db.auth.currentUser?.id != id) {
                await stop();
                return;
              }
              final ok = await _db.rpc('qm_dispatch_update', params: {
                'x': p.latitude, 'y': p.longitude,
              }).timeout(const Duration(seconds: 10));
              if (token != _generation) return;
              if (ok != true) {
                await stop();
              } else {
                _set(TrackingState.active);
              }
              return;
            }
            final result = await _db.rpc('qm_rider_report_location', params: {
              'p_delivery_id': id, 'p_lat': p.latitude, 'p_lng': p.longitude,
              'p_accuracy_m': p.accuracy, 'p_speed_mps': p.speed, 'p_heading_deg': p.heading,
            }).timeout(const Duration(seconds: 10));
            if (token != _generation) return;
            if (result == 'not_active') {
              await stop();
            } else {
              _set(result == 'ok' || result == 'too_frequent'
                  ? TrackingState.active : TrackingState.failed);
            }
          } on PostgrestException {
            if (token == _generation) await stop();
          } catch (_) {
            if (token == _generation) _set(TrackingState.failed);
          } finally {
            sending = false;
          }
        },
        onError: (Object error) {
          if (token == _generation) _set(TrackingState.serviceDisabled);
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (token == _generation) _set(TrackingState.failed);
    }
  }

  Future<void> openSettings() async {
    if (state == TrackingState.serviceDisabled) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  Future<void> stop() async {
    ++_generation;
    final sub = _sub;
    _sub = null;
    _deliveryId = null;
    _set(TrackingState.off);
    await sub?.cancel();
    if (dispatch && sub != null && _db.auth.currentUser != null) {
      try {
        await _db.rpc('qm_dispatch_update', params: {'x': null, 'y': null})
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        // The server also hides fixes older than one minute.
      }
    }
  }

  void _set(TrackingState next) {
    if (state == next) return;
    state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    ++_generation;
    _sub?.cancel();
    super.dispose();
  }
}
