import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum TrackingState { off, connecting, failed, active, needsPermission, serviceDisabled }

bool usableDispatchFix(Position p, DateTime now) {
  final age = now.difference(p.timestamp);
  return !p.isMocked && p.accuracy.isFinite && p.accuracy > 0 &&
      p.accuracy <= 150 && p.latitude.abs() <= 90 && p.longitude.abs() <= 180 &&
      age >= const Duration(seconds: -5) && age <= const Duration(seconds: 30);
}

/// Fall back to the Android system provider when fused location stalls.
/// Every completion is gated so a cancelled session cannot upload a late fix.
Future<Position?> acquireDispatchFix({
  required Future<Position> Function(bool native) request,
  required bool Function() current,
  Duration timeout = const Duration(seconds: 12),
}) async {
  for (final native in [false, true]) {
    if (!current()) return null;
    try {
      final p = await request(native).timeout(timeout);
      if (!current()) return null;
      if (usableDispatchFix(p, DateTime.now())) return p;
    } catch (_) {
      // The next provider may still have a current fix.
    }
  }
  return null;
}

/// Separate explicit opt-ins for the dispatcher and the active order buyer.
class RiderLocationTracker extends ChangeNotifier {
  RiderLocationTracker(this._db, {this.dispatch = false});
  final bool dispatch;

  final SupabaseClient _db;
  StreamSubscription<Position>? _sub;
  Timer? _watchdog;
  DateTime? lastSent;
  double? accuracy;
  bool noSignal = false;
  void _cancelTimer() {
    _watchdog?.cancel();
    _watchdog = null;
    lastSent = null;
    accuracy = null;
    noSignal = false;
  }
  String? _deliveryId;
  int _generation = 0;
  String? get deliveryId => _deliveryId;
  TrackingState state = TrackingState.off;

  Future<void> start(String id) async {
    final token = ++_generation;
    _cancelTimer();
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
      Future<void> publish(Position p) async {
          if (dispatch && !usableDispatchFix(p, DateTime.now())) return;
          final now = DateTime.now();
          if (token != _generation || sending || now.difference(last).inSeconds < 5 ||
              now.difference(p.timestamp).inSeconds > 60) return;
          sending = true;
          noSignal = false;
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
                lastSent = DateTime.now();
                accuracy = p.accuracy;
                noSignal = false;
                if (state == TrackingState.active) {
                  notifyListeners();
                } else {
                  _set(TrackingState.active);
                }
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
            if (token == _generation) {
              if (dispatch) {
                _set(TrackingState.failed);
              } else {
                await stop();
              }
            }
          } catch (_) {
            if (token == _generation) _set(TrackingState.failed);
          } finally {
            sending = false;
          }
      }

      bool current() => token == _generation && _db.auth.currentUser?.id == id;
      bool needsFix() => current() && !sending && (lastSent == null ||
          DateTime.now().difference(lastSent!) >= const Duration(seconds: 20));
      var acquiring = false;
      Future<void> recover() async {
        if (acquiring || !needsFix()) return;
        acquiring = true;
        try {
          if (!await Geolocator.isLocationServiceEnabled()) {
            if (current()) _set(TrackingState.serviceDisabled);
            return;
          }
          final permission = await Geolocator.checkPermission();
          if (!current()) return;
          if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) {
            _set(TrackingState.needsPermission);
            return;
          }
          final fix = await acquireDispatchFix(
            current: needsFix,
            request: (native) => Geolocator.getCurrentPosition(
              locationSettings: AndroidSettings(
                forceLocationManager: native,
                accuracy: LocationAccuracy.high,
                timeLimit: const Duration(seconds: 11),
              ),
            ),
          );
          if (!needsFix()) return;
          if (fix != null) {
            await publish(fix);
          } else {
            noSignal = true;
            _set(TrackingState.failed);
          }
        } catch (_) {
          if (current()) _set(TrackingState.failed);
        } finally {
          acquiring = false;
        }
      }

      if (dispatch) {
        _watchdog = Timer.periodic(const Duration(seconds: 12), (_) {
          if (!current()) return;
          if (lastSent != null && DateTime.now().difference(lastSent!).inSeconds >= 48 &&
              state == TrackingState.active) {
            noSignal = true;
            _set(TrackingState.failed);
          }
          unawaited(recover());
        });
        unawaited(recover());
      }
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        publish,
        onError: (Object error) {
          if (token != _generation) return;
          if (dispatch) {
            unawaited(recover());
          } else {
            _set(TrackingState.serviceDisabled);
          }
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
    _cancelTimer();
    final wasSharing = _deliveryId != null;
    final sub = _sub;
    _sub = null;
    _deliveryId = null;
    _set(TrackingState.off);
    await sub?.cancel();
    if (dispatch && wasSharing && _db.auth.currentUser != null) {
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
    _cancelTimer();
    _sub?.cancel();
    super.dispose();
  }
}
