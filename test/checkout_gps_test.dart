import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/checkout_gps.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const valid = {'lat':34.43,'lng':70.45,'ageMs':500,'accuracy':7.0};
  test('only fresh and precise coordinates are accepted', () {
    expect(CheckoutGps.validate(valid).lng,70.45);
    for(final invalid in [
      {'ageMs':15001},{'ageMs':-1},{'accuracy':51.0},{'accuracy':0},
      {'lat':91.0},{'lng':181.0},{'lat':double.nan},{'lng':null},
    ]) {
      expect(()=>CheckoutGps.validate({...valid,...invalid}),throwsA(isA<PlatformException>()));
    }
  });
  test('each checkout requests a new fix even when VPN is active', () async {
    final messenger=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var fixes=0;
    messenger.setMockMethodCallHandler(CheckoutGps.channel,(call)async{
      if(call.method=='vpn')return true;
      if(call.method=='fix'){fixes++;return valid;}
      throw StateError(call.method);
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(CheckoutGps.channel,null));
    expect(await CheckoutGps.vpn(),isTrue);
    expect((await CheckoutGps.locate()).lat,34.43);
    await CheckoutGps.locate();
    expect(fixes,2);
  });
}
