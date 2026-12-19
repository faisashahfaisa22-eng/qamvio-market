import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_rider/assigned_jobs.dart';

void main() {
  test('admin rider sees only own active jobs across both statuses and pages', () async {
    final ids = await assignedIds('me', (status, offset) async {
      if (status == 'picked_up') {
        return [{'delivery_id': 'picked', 'rider_id': 'me'}];
      }
      if (offset == 0) {
        return List.generate(100, (i) => {
          'delivery_id': 'd$i', 'rider_id': i.isEven ? null : 'someone else',
        });
      }
      return [{'delivery_id': 'mine', 'rider_id': 'me'}];
    });
    expect(ids, {'mine', 'picked'});
    final rows = [
      {'delivery_id': 'd0', 'delivery_status': 'assigned'},
      {'delivery_id': 'd1', 'delivery_status': 'assigned'},
      {'delivery_id': 'mine', 'delivery_status': 'assigned'},
      {'delivery_id': 'picked', 'delivery_status': 'picked_up'},
      {'delivery_id': 'old', 'delivery_status': 'delivered'},
    ];
    expect(activeJobs(rows, ids), rows.sublist(2, 4));
    expect(activeJobs(rows, <String>{}), isEmpty);
    expect(activeJobs(rows.sublist(2), null), rows.sublist(2, 4));
  });
}
