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
  test('stalled provider switches to native GPS', () async {
    final calls=<bool>[];
    final result=await acquireDispatchFix(current:()=>true,timeout:const Duration(milliseconds:10),
      request:(native){
        calls.add(native);
        return native ? Future.value(fix()) : Completer<Position>().future;
      });
    expect(calls,[false,true]);
    expect(result?.latitude,34.43);
  });
  test('reject stale, imprecise and mock fixes', () {
    for(final p in [fix(age:61),fix(accuracy:500),fix(mocked:true)]){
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
