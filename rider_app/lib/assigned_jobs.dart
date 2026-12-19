// Administrator accounts see every delivery in the details RPC. Restrict
// their detail request to IDs assigned to this rider, including after restarts.
Future<Set<String>> assignedIds(
  String riderId,
  Future<List<dynamic>> Function(String status, int offset) page,
) async {
  final ids = <String>{};
  for (final status in ['assigned', 'picked_up']) {
    for (var offset = 0; ; offset += 100) {
      final rows = await page(status, offset);
      for (final row in rows) {
        final id = row['delivery_id'];
        if (row['rider_id'] == riderId && id is String && id.isNotEmpty) {
          ids.add(id);
        }
      }
      if (rows.length < 100) break;
    }
  }
  return ids;
}

List<dynamic> activeJobs(List<dynamic> rows, Set<String>? allowed) {
  return rows.where((row) {
    final status = row['delivery_status'];
    return (status == 'assigned' || status == 'picked_up') &&
        (allowed == null || allowed.contains(row['delivery_id']));
  }).toList();
}
