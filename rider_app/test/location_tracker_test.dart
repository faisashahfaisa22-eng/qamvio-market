import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_rider/location_tracker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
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
