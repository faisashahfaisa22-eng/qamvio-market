String sellerNotificationTitle(Object? value) {
  final title = value?.toString() ?? '';
  return switch (title) {
    'New order received' => 'نوی فرمایش راغی',
    'Shop approved' => 'دوکان مو تایید شو',
    _ => title,
  };
}

String sellerNotificationBody(Object? value) {
  final body = value?.toString() ?? '';
  final orderMatch = RegExp(
    r'A new order (QM-[A-Z0-9]+) has been placed\\.',
  ).firstMatch(body);
  if (orderMatch != null) {
    return 'یو نوی فرمایش ثبت شو. د فرمایش شمېره: ${orderMatch.group(1)}';
  }
  return body;
}
