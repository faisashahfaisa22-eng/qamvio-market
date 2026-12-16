import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/core/order_workflow.dart';

void main() {
  group('Seller order progression', () {
    test('placed advances to accepted', () {
      expect(SellerOrderWorkflow.nextStatus('placed'), 'accepted');
    });

    test('accepted advances to preparing', () {
      expect(SellerOrderWorkflow.nextStatus('accepted'), 'preparing');
    });

    test('preparing advances to ready', () {
      expect(SellerOrderWorkflow.nextStatus('preparing'), 'ready');
    });

    test('ready and delivery or terminal states cannot be advanced by Seller',
        () {
      for (final status in [
        'ready',
        'out_for_delivery',
        'delivered',
        'cancelled',
        'refunded',
        'unknown',
      ]) {
        expect(SellerOrderWorkflow.nextStatus(status), isNull);
      }
    });
  });
}
