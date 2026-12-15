/// Shared client-side estimate for QAMVIO delivery fees.
///
/// The first kilogram is included in [baseFee]. Each additional started
/// kilogram costs [perKgFee]. The server remains authoritative at checkout.
class DeliveryPricing {
  DeliveryPricing._();

  static int estimate({
    required int subtotal,
    required num totalWeightKg,
    required int baseFee,
    required int perKgFee,
    int? freeAbove,
  }) {
    if (freeAbove != null && subtotal >= freeAbove) return 0;

    final roundedKg = totalWeightKg.ceil();
    final extraKg = roundedKg > 1 ? roundedKg - 1 : 0;
    return baseFee + perKgFee * extraKg;
  }
}
