import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/core/delivery_pricing.dart';

void main() {
  group('Jalalabad delivery pricing', () {
    const base = 50;
    const perExtraKg = 10;
    const freeAbove = 2000;

    int fee({required int subtotal, required num weight}) {
      return DeliveryPricing.estimate(
        subtotal: subtotal,
        totalWeightKg: weight,
        baseFee: base,
        perKgFee: perExtraKg,
        freeAbove: freeAbove,
      );
    }

    test('base fee includes the first kilogram', () {
      expect(fee(subtotal: 1000, weight: 0.25), 50);
      expect(fee(subtotal: 1000, weight: 1), 50);
    });

    test('charges each additional started kilogram', () {
      expect(fee(subtotal: 1000, weight: 1.1), 60);
      expect(fee(subtotal: 1000, weight: 2), 60);
      expect(fee(subtotal: 1000, weight: 2.1), 70);
    });

    test('free delivery starts at the configured threshold', () {
      expect(fee(subtotal: 1999, weight: 1), 50);
      expect(fee(subtotal: 2000, weight: 3), 0);
      expect(fee(subtotal: 2500, weight: 5), 0);
    });
  });
}
