import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/state/order_tracking.dart';

void main() {
  group('Buyer order tracking labels', () {
    test('maps order statuses to Pashto labels', () {
      expect(buyerOrderStatusLabel('placed'), 'نوی فرمایش');
      expect(buyerOrderStatusLabel('out_for_delivery'), 'په لاره کې');
      expect(buyerOrderStatusLabel('delivered'), 'تحویل شوی');
    });

    test('maps COD payment states to clear Pashto labels', () {
      expect(buyerPaymentStatusLabel('pending'), 'پیسې لا نه دي ترلاسه شوې');
      expect(buyerPaymentStatusLabel('collected'), 'پیسې ترلاسه شوې');
    });

    test('maps delivery states to Pashto labels', () {
      expect(
        buyerDeliveryStatusLabel('assigned'),
        'د ډرایور ټاکل کېدو ته انتظار',
      );
      expect(
        buyerDeliveryStatusLabel('assigned', riderAssigned: true),
        'ډرایور ته سپارل شوی',
      );
      expect(buyerDeliveryStatusLabel('picked_up'), 'له دوکان څخه اخیستل شوی');
      expect(buyerDeliveryStatusLabel('delivered'), 'تحویل شوی');
    });

    test('returns an empty timestamp for missing or invalid dates', () {
      expect(buyerTrackingTimestamp(null), isEmpty);
      expect(buyerTrackingTimestamp('not-a-date'), isEmpty);
    });
  });
}
