import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_admin/control_center.dart';

void main(){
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
