String buyerOrderStatusLabel(String status) => switch (status) {
  'placed' => 'نوی فرمایش',
  'accepted' => 'منل شوی',
  'preparing' => 'چمتو کېږي',
  'ready' => 'د لېږلو لپاره تیار',
  'out_for_delivery' => 'په لاره کې',
  'delivered' => 'تحویل شوی',
  'cancelled' => 'لغوه شوی',
  'refunded' => 'Refund شوی',
  _ => status,
};

String buyerPaymentStatusLabel(String status) => switch (status) {
  'pending' => 'پیسې لا نه دي ترلاسه شوې',
  'collected' => 'پیسې ترلاسه شوې',
  'failed' => 'د پیسو ترلاسه کول ناکام شول',
  'refunded' => 'پیسې بېرته ورکړل شوې',
  _ => status,
};

String buyerDeliveryStatusLabel(String status) => switch (status) {
  'assigned' => 'ډرایور ته سپارل شوی',
  'picked_up' => 'له دوکان څخه اخیستل شوی',
  'delivered' => 'تحویل شوی',
  'failed' => 'د لېږد هڅه ناکامه شوه',
  _ => status,
};

String buyerTrackingTimestamp(Object? value) {
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  if (parsed == null) return '';
  final local = parsed.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
}
