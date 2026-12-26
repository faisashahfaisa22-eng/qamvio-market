import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_admin/control_center.dart';

void main(){
  test('future rider fixes are hidden and completed refunds stay closed',(){
    final now = DateTime.utc(2026,1,1);
    expect(point(freshFleetRow({'lat':34,'lng':70,
      'updated':now.add(const Duration(minutes:1)).toIso8601String()},now)),isNull);
    expect(financialActions('refunds','requested'),['approve','reject']);
    expect(financialActions('refunds','processed'),isEmpty);
    expect(financialActions('refunds','rejected'),isEmpty);
  });
  test('preserve exact rider coordinates and expire only the rider marker',(){
    final now=DateTime.utc(2026,1,1);
    final row=<String,dynamic>{'lat':34.12345,'lng':70.56789,'updated':now.toIso8601String(),'shop_lat':35,'shop_lng':71};
    final position=point(freshFleetRow(row,now))!;
    expect(position.latitude,34.12345);
    expect(position.longitude,70.56789);
    final old=freshFleetRow(row,now.add(const Duration(seconds:26)));
    expect(point(old),isNull);
    expect(point(old,'shop_')?.latitude,35);
  });
  test('center on first visible rider only after GPS arrives',(){
    final rows=<RecordData>[{'status':'online','name':'Wait'}];
    expect(firstFleetFix(rows,'all',''),isNull);
    rows.add({'status':'online','name':'Sam','lat':34,'lng':70});
    expect(firstFleetFix(rows,'all','')?.latitude,34);
    expect(firstFleetFix(rows,'all','Wait'),isNull);
  });
  test('availability and GPS are independent, filter and search use real fields',(){
    final row=<String,dynamic>{'id':'r','name':'Test Driver','status':'online','zone':'Test area'};
    expect(matchesRider(row,'online','driver'),isTrue);
    expect(matchesRider(row,'gps',''),isFalse);
    expect(matchesRider(row,'offline',''),isFalse);
    expect(matchesRider({...row,'lat':34,'lng':70},'gps','area'),isTrue);
  });
  test('contact details only join by rider ID and cannot replace current status',(){
    final rows=enrichFleet([{'id':'one','status':'online'},{'id':'two'}],
      [{'rider_id':'two','phone':'123'},{'rider_id':'one','phone':'456','status':'offline'}]);
    expect(rows.first['phone'],'456');
    expect(rows.first['status'],'online');
    expect(matchesRider(rows.first,'online','456'),isTrue);
    expect(matchesRider(rows.last,'all','456'),isFalse);
  });
  test('missing heartbeat has no invented time',(){
    final now=DateTime.utc(2026,1,1,9,10);
    expect(lastContact(null,now),'نه ده ثبت شوې');
    expect(lastContact('2026-01-01T09:05:00Z',now),'5 دقیقې مخکې');
  });
  test('GPS distance and missing or invalid fixes',(){
    final p=point({'lat':34,'lng':70});
    expect(km(p,p),0);
    expect(km(p,point({'lat':35,'lng':70})),closeTo(111.19,0.1));
    expect(km(p,null),double.infinity);
    expect(point({'lat':100,'lng':70}),isNull);
  });
  test('Settled funds have no duplicate payment buttons',(){
    expect(financialActions('payouts','paid'),isEmpty);
    expect(financialActions('refunds','approved'),['process']);
    expect(financialActions('rider_settlements','verified'),isEmpty);
  });
}
