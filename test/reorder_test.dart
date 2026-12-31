import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/state/cart_store.dart';

void main(){
  test('Reorder is atomic across stock, shops and existing items',(){
    final cart=CartStore();
    final row={'id':'a','qty':2,'shop_id':'s','price':15,'stock_qty':3};
    expect(()=>cart.restoreOrder([row,{...row,'id':'b','qty':4}]),throwsFormatException);
    expect(()=>cart.restoreOrder([row,{...row,'id':'b','shop_id':'other'}]),throwsFormatException);
    expect(cart.count,0);
    cart.restoreOrder([row]);
    expect(cart.total,30);
    expect(()=>cart.restoreOrder([row]),throwsFormatException);
    expect(cart.count,2);
  });
}
