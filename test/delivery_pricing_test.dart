import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/core/delivery_pricing.dart';

void main() {
  group('Delivery pricing', () {
    test('base fee includes the first kilogram', () {
      expect(
        DeliveryPricing.estimate(
          subtotal: 1000,
          totalWeightKg: 1,
          baseFee: 50,
          perKgFee: 10,
        ),
        50,
      );
    });

    test('charges each additional started kilogram using zone rates', () {
      expect(
        DeliveryPricing.estimate(
          subtotal: 1000,
          totalWeightKg: 1.1,
          baseFee: 70,
          perKgFee: 15,
        ),
        85,
      );
      expect(
        DeliveryPricing.estimate(
          subtotal: 1000,
          totalWeightKg: 2,
          baseFee: 70,
          perKgFee: 15,
        ),
        85,
      );
      expect(
        DeliveryPricing.estimate(
          subtotal: 1000,
          totalWeightKg: 2.1,
          baseFee: 70,
          perKgFee: 15,
        ),
        100,
      );
    });

    test('free delivery starts at the configured zone threshold', () {
      expect(
        DeliveryPricing.estimate(
          subtotal: 1999,
          totalWeightKg: 3,
          baseFee: 70,
          perKgFee: 15,
          freeAbove: 2000,
        ),
        100,
      );
      expect(
        DeliveryPricing.estimate(
          subtotal: 2000,
          totalWeightKg: 3,
          baseFee: 70,
          perKgFee: 15,
          freeAbove: 2000,
        ),
        0,
      );
    });

    test('zones without a free-delivery threshold always use their rates', () {
      expect(
        DeliveryPricing.estimate(
          subtotal: 10000,
          totalWeightKg: 1,
          baseFee: 90,
          perKgFee: 20,
        ),
        90,
      );
    });
  });
}
