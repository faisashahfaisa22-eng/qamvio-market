import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/core/seller_notification_copy.dart';

void main() {
  group('Seller notification copy', () {
    test('translates new-order notification title to Pashto', () {
      expect(sellerNotificationTitle('New order received'), 'نوی فرمایش راغی');
    });

    test('translates new-order body and preserves its order number', () {
      expect(
        sellerNotificationBody(
          'A new order QM-235C054BFF1D has been placed.',
        ),
        'یو نوی فرمایش ثبت شو. د فرمایش شمېره: QM-235C054BFF1D',
      );
    });

    test('keeps unknown notification copy unchanged', () {
      expect(sellerNotificationTitle('Other title'), 'Other title');
      expect(sellerNotificationBody('Other body'), 'Other body');
    });
  });
}
