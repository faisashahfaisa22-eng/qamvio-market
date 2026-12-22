import 'dart:async';
import 'package:http/http.dart' show ClientException;
import 'package:qamvio_rider/rider_connection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_rider/assigned_jobs.dart';

void main() {
  test('connection closed before headers recovers with a fresh request', () async {
    var calls = 0;
    final value = await riderRead(() async {
      calls++;
      if (calls == 1) throw ClientException('Connection closed before full header was received');
      return true;
    }, sessionCurrent: () => true, delays: const [Duration.zero]);
    expect(value, isTrue);
    expect(calls, 2);
  });
  test('timeout retries are bounded, later polls can restore initial load', () async {
    var calls = 0;
    await expectLater(riderRead(() {
      calls++;
      return Completer<bool>().future;
    }, sessionCurrent: () => true, timeout: const Duration(milliseconds: 5),
       delays: const [Duration.zero,Duration.zero]),throwsA(isA<TimeoutException>()));
    expect(calls,3);
    expect(shouldRefreshRider(signedIn:true,busy:false,awaitingApproval:false),isTrue);
    expect(shouldRefreshRider(signedIn:true,busy:true,awaitingApproval:false),isFalse);
    expect(shouldRefreshRider(signedIn:false,busy:false,awaitingApproval:false),isFalse);
    expect(shouldRefreshRider(signedIn:true,busy:false,awaitingApproval:true),isFalse);
  });
  test('do not retry business errors or reads after logout', () async {
    var calls = 0;
    await expectLater(riderRead(() async {
      calls++;
      throw StateError('permission');
    }, sessionCurrent: () => true,delays:const [Duration.zero]),throwsStateError);
    expect(calls,1);
    var active=true;
    await expectLater(riderRead(() async {
      calls++;
      active=false;
      throw ClientException('closed');
    },sessionCurrent:()=>active,delays:const [Duration.zero]),throwsA(isA<RiderSessionChanged>()));
    expect(calls,2);
  });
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
