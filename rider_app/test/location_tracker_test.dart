import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_rider/location_tracker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Position fix({int age=0,double accuracy=8,bool mocked=false}) => Position(
  latitude:34.43,longitude:70.45,timestamp:DateTime.now().subtract(Duration(seconds:age)),
  accuracy:accuracy,altitude:0,altitudeAccuracy:0,heading:0,headingAccuracy:0,
  speed:0,speedAccuracy:0,isMocked:mocked);

void main() {
  test('delivery fixes reject mock, future, stale and repeated readings', () {
    final current = fix(accuracy: 50);
    final now = current.timestamp;
    expect(usableDeliveryFix(current, now), isTrue);
    expect(usableDeliveryFix(current, now, previous: now), isFalse);
    expect(usableDeliveryFix(current, now.subtract(const Duration(seconds: 3))), isFalse);
    expect(usableDeliveryFix(current, now.add(const Duration(seconds: 26))), isFalse);
    expect(usableDeliveryFix(fix(mocked: true), now), isFalse);
    expect(usableDeliveryFix(fix(accuracy: 51), now), isFalse);
  });
  test('fresh accurate fix accepted once and cannot regress', () {
    final p=fix(accuracy:25);
    final now=DateTime.now();
    expect(usableDispatchFix(p,now),isTrue);
    expect(usableDispatchFix(p,now,previous:p.timestamp),isFalse);
    expect(usableDispatchFix(fix(age:4),now,previous:p.timestamp),isFalse);
  });
  test('stalled native GPS switches to fused provider', () async {
    final calls=<bool>[];
    final result=await acquireDispatchFix(current:()=>true,timeout:const Duration(milliseconds:10),
      request:(native){
        calls.add(native);
        return !native ? Future.value(fix()) : Completer<Position>().future;
      });
    expect(calls,[true,false]);
    expect(result?.latitude,34.43);
  });
  test('reject stale, imprecise and mock fixes', () {
    for(final p in [fix(age:9),fix(accuracy:26),fix(mocked:true)]){
      expect(usableDispatchFix(p,DateTime.now()),isFalse);
    }
  });
  test('stop while awaiting GPS discards the position', () async {
    var active=true;
    final result=await acquireDispatchFix(current:()=>active,request:(native)async{
      active=false;
      return fix();
    });
    expect(result,isNull);
  });
  test('stopping during setup invalidates the pending GPS request', () async {
    final db = SupabaseClient('https://example.invalid', 'test');
    final tracker = RiderLocationTracker(db);
    expect(tracker.state, TrackingState.off);
    final request = tracker.start('delivery');
    expect(tracker.deliveryId, 'delivery');
    await tracker.stop();
    await request;
    expect(tracker.deliveryId, isNull);
    expect(tracker.state, TrackingState.off);
    tracker.dispose();
    await db.dispose();
  });
}
