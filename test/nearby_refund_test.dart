import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/main.dart';

void main() {
  test('distance accepts valid coordinates and ignores missing or invalid shops', () {
    const fix = (lat: 34.0, lng: 70.0, accuracy: 10.0);
    expect(shopDistanceKm(fix, {'lat': 34, 'lng': 70}), 0);
    expect(shopDistanceKm(fix, {'lat': 34.1, 'lng': 70}), closeTo(11.12, .02));
    expect(shopDistanceKm(fix, {'lat': 91, 'lng': 70}), isNull);
    expect(shopDistanceKm(fix, {'lat': double.nan, 'lng': 70}), isNull);
    expect(shopDistanceKm(fix, {}), isNull);
  });

  test('refund cap reserves pending, approved and processed amounts only', () {
    expect(refundableAmount(1000, [
      {'status':'requested', 'amount':100},
      {'status':'approved', 'amount':200},
      {'status':'processed', 'amount':300},
      {'status':'rejected', 'amount':400},
    ]), 400);
    expect(refundableAmount(100, [{'amount':101}]), 0);
    expect(refundableAmount(100, [{}]), 0);
    expect(refundableAmount(100, []), 100);
  });
}
