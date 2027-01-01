import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/core/purchase.dart';
void main(){
 test('Phone formats and invalid numbers',(){
 for(final value in ['۰۷۰۰۱۲۳۴۵۶','٠٧٠٠١٢٣٤٥٦','+93 700 123 456','0093700123456']){
 expect(afghanPhone(value),'+93700123456');
 }
 for(final v in ['','+930700123456','070012345','07001234567','+92700123456']){expect(afghanPhone(v),'');}
 });
 test('Discount rounds down on merchandise only',(){
 expect(payable(1999,60,5),1960);
 expect(payable(2600,0,0),2600);
 });
}
