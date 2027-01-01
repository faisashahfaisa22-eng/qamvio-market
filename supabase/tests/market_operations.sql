-- Disposable Supabase CI database only. Roll back all fixtures and role changes.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(1);
DO $test$
DECLARE
  buyer uuid := gen_random_uuid();
  rider uuid := gen_random_uuid();
  admin_user uuid := gen_random_uuid();
  seller uuid := gen_random_uuid();
  zone uuid := gen_random_uuid();
  shop uuid := gen_random_uuid();
  ord uuid := gen_random_uuid();
  delivery uuid := gen_random_uuid();
  prod uuid := gen_random_uuid();
  addr uuid := gen_random_uuid();
  payload jsonb; receipt jsonb;
  code text;
BEGIN
  INSERT INTO auth.users(id) VALUES (buyer),(rider),(admin_user),(seller);
  INSERT INTO public.user_roles(user_id,role)
    VALUES (rider,'rider'),(admin_user,'admin'),(seller,'seller');
  INSERT INTO public.delivery_zones(id,name,province,district,base_fee)
    VALUES (zone,'Test','CI',zone::text,20);
  INSERT INTO public.riders(user_id,zone_id,is_available,last_seen_at) VALUES (rider,zone,true,now());
  INSERT INTO public.shops(id,owner_id,name,district,status,approved_by,approved_at)
    VALUES (shop,seller,'Test shop',zone::text,'approved',admin_user,now());
  INSERT INTO public.addresses(id,user_id,province,district,street,zone_id)
    VALUES(addr,buyer,'CI',zone::text,'Test street',zone);
  INSERT INTO public.products(id,shop_id,name,stock_qty,price)
    VALUES(prod,shop,'Test offer',5,100);
  if not qamvio_private.shop_open('22:00','03:00','01:00') or qamvio_private.shop_open('08:00','17:00','17:00') then raise exception 'Hours'; end if;
  SET LOCAL ROLE authenticated;
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  payload:=jsonb_build_object('token',gen_random_uuid(),'address',addr,'items',jsonb_build_array(jsonb_build_object('product_id',prod,'qty',1,'expected_price',100)));
  payload:=payload||'{"phone":"+93700000000","recipient":"Test Buyer","total":120}'::jsonb;
  begin
    perform public.qm_purchase('checkout',shop,payload||'{"total":119}'::jsonb);
    raise exception 'Quote mismatch accepted';
  exception when raise_exception then if sqlerrm<>'Quote changed' then raise; end if; end;
  receipt:=public.qm_purchase('checkout',shop,payload);
  if receipt is distinct from public.qm_purchase('checkout',shop,payload) then raise exception 'Retry failed'; end if;
  begin
    perform public.qm_purchase('contact',(receipt->>'order_id')::uuid,'{}');
    raise exception 'Forbidden contact';
  exception when raise_exception then if sqlerrm<>'Access denied' then raise; end if; end;
  if receipt is distinct from public.qm_market_ops('checkout',shop,payload) or (select count(*) from public.orders where shop_id=shop)<>1 then raise exception 'Duplicate'; end if;
  perform public.qm_market_ops('nearby',null,'{"lat":34,"lng":69}');
  perform public.qm_market_ops('report',(receipt->>'order_id')::uuid,'{"reason":"Missing item"}');
  begin
   perform public.qm_market_ops('admin');
   raise exception 'Unauthorized access';
  exception when raise_exception then if sqlerrm<>'Operation not available' then raise; end if; end;
  perform set_config('request.jwt.claim.sub',seller::text,true);
  if public.qm_purchase('contact',(receipt->>'order_id')::uuid,'{}')->>'phone' is distinct from '+93700000000' then raise exception 'Seller contact'; end if;
  perform public.qm_purchase('estimate',shop,'{"minutes":45}');
  perform public.qm_purchase('shops',null,jsonb_build_object('ids',jsonb_build_array(shop)));
  perform public.qm_purchase('timing',shop,'{}');
  perform public.qm_market_ops('summary',shop);
  perform public.qm_market_ops('costs',shop,'{"amount":50}');
  perform public.qm_market_ops('hours',shop,'{"opens":"08:00","closes":"18:00","prep":20}');
  perform public.qm_market_ops('reserved',shop);
  perform set_config('request.jwt.claim.sub',rider::text,true);
  perform public.qm_market_ops('rider');
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  perform public.qm_market_ops('rates',null,'{"rider":70,"discount":5,"points":1}');
  perform public.qm_market_ops('costs',null,'{"amount":10}');
  perform public.qm_market_ops('admin');
  perform public.qm_market_ops('zones');
  perform public.qm_market_ops('issues');
  reset role;
  delete from qamvio_private.hours h where h.shop=(select o.shop_id from public.orders o where o.id=(receipt->>'order_id')::uuid);
  update public.orders set status='delivered',delivered_at=now() where id=(receipt->>'order_id')::uuid;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  if public.qm_market_ops('receipt',(payload->>'token')::uuid) is distinct from receipt then raise exception 'Missing receipt'; end if;
  payload:=payload||jsonb_build_object('token',gen_random_uuid());
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  perform public.qm_purchase('configure',null,'{"otp":true}');
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  begin
    perform public.qm_purchase('checkout',shop,payload);
    raise exception 'OTP bypass';
  exception when raise_exception then if sqlerrm<>'Verify phone' then raise; end if; end;
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  perform public.qm_purchase('configure',null,'{"otp":false}');
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  receipt:=public.qm_purchase('checkout',shop,payload||'{"total":115}'::jsonb);
  reset role;
  if (receipt->>'discount')::int is distinct from 5 or not exists(
    select from public.orders o join public.payments p on p.order_id=o.id join public.deliveries d on d.order_id=o.id
    join qamvio_private.fees f on f.ticket=o.id where o.id=(receipt->>'order_id')::uuid
    and o.total=p.amount and o.total=d.cod_to_collect and o.total=o.subtotal+o.delivery_fee-5 and f.rider_amount=round(o.delivery_fee*0.7))
  then raise exception 'Inconsistent fee, COD or loyalty discount'; end if;

  ord:=(receipt->>'order_id')::uuid;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',seller::text,true);
  perform public.qm_seller_update_order_status(ord,'accepted');
  perform public.qm_seller_update_order_status(ord,'preparing');
  perform public.qm_seller_update_order_status(ord,'ready');
  perform set_config('request.jwt.claim.sub',rider::text,true);
  delivery:=public.qm_rider_claim_job(ord);
  if not exists(select from public.qm_rider_order_details_v2() z where z.order_id=ord and z.buyer_phone='+93700000000' and z.buyer_name='Test Buyer') then raise exception 'Rider contact'; end if;
  perform public.qm_rider_update_delivery(delivery,'picked_up');
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  select otp into strict code from public.qm_buyer_get_delivery_otp(delivery);
  perform set_config('request.jwt.claim.sub',rider::text,true);
  if public.qm_rider_complete_delivery(delivery,code,115) is distinct from 'delivered'
    then raise exception 'Discounted delivery failed'; end if;
  if (public.qm_market_ops('rider')->>'نن د ډرېور عاید (AFN)')::int is distinct from 14
    or (public.qm_market_ops('rider')->>'د تصفیې لپاره (AFN)')::int is distinct from 115
    then raise exception 'Rider totals incorrect'; end if;
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  begin
    perform public.qm_buyer_request_refund((receipt->>'order_id')::uuid,96,'Above paid merchandise value');
    raise exception 'Over-refund was allowed';
  exception when raise_exception then
    if sqlerrm<>'Refund exceeds the remaining refundable merchandise amount' then raise; end if;
  end;
  perform public.qm_buyer_request_refund((receipt->>'order_id')::uuid,95,'Full paid merchandise value');
  if jsonb_array_length(public.qm_purchase('returns',ord,'{}'))<>1 then raise exception 'Return status'; end if;
  perform set_config('request.jwt.claim.sub',seller::text,true);
  if public.qm_purchase('contact',ord,'{}')<>'{}'::jsonb then raise exception 'Contact visible after delivery'; end if;
  reset role;
end $test$;
select extensions.pass('market operations, roles, retry, schedule and reports');
select * from extensions.finish();
rollback;
