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
  code text;
  result text;
BEGIN
  INSERT INTO auth.users(id) VALUES (buyer),(rider),(admin_user),(seller);
  INSERT INTO public.user_roles(user_id,role)
    VALUES (rider,'rider'),(admin_user,'admin'),(seller,'seller');
  INSERT INTO public.delivery_zones(id,name,province,district)
    VALUES (zone,'Test','CI',zone::text);
  INSERT INTO public.riders(user_id,zone_id,is_available,last_seen_at) VALUES (rider,zone,true,now());
  INSERT INTO public.shops(id,owner_id,name,district,status,approved_by,approved_at)
    VALUES (shop,seller,'Test shop',zone::text,'approved',admin_user,now());
  INSERT INTO public.addresses(id,user_id,province,district,street,zone_id)
    VALUES(addr,buyer,'CI',zone::text,'Test street',zone);
  INSERT INTO public.products(id,shop_id,name,stock_qty,price)
    VALUES(prod,shop,'Test offer',5,100);
  insert into public.orders(id,buyer_id,shop_id,delivery_zone_id,delivery_province,delivery_district,delivery_street,subtotal,total,commission_pct,commission_amount,status)
  values(ord,buyer,shop,zone,'CI',zone::text,'test',100,100,0,0,'ready');
  insert into public.deliveries(id,order_id,cod_to_collect) values(delivery,ord,100);
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',buyer::text,true);
  if public.qm_dispatch_update(34,70) then raise exception 'Buyer tracked'; end if;
  begin
    perform public.qm_control_center('fleet');
    raise exception 'Buyer access';
  exception when raise_exception then if sqlerrm<>'Admin only' then raise; end if; end;
  perform set_config('request.jwt.claim.sub',rider::text,true);
  if not public.qm_dispatch_update(34,70) then raise exception 'GPS failed'; end if;
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  foreach code in array array['summary','products','sales','zones','categories','pickup'] loop
    perform public.qm_control_center(code,shop);
  end loop;
  if not exists(select from jsonb_array_elements(public.qm_control_center('fleet')) x where x->>'id'=rider::text and x->>'lat'='34') then raise exception 'Missing GPS'; end if;
  reset role;
  update qamvio_private.dispatch_position set updated=now()-interval '61 seconds' where dispatch_position.rider=(select user_id from public.riders where zone_id=zone);
  set local role authenticated;
  if exists(select from jsonb_array_elements(public.qm_control_center('fleet')) x where x->>'id'=rider::text and x->>'lat' is not null) then raise exception 'Stale GPS'; end if;
  perform set_config('request.jwt.claim.sub',rider::text,true);
  perform public.qm_dispatch_update(34,70);
  perform public.qm_dispatch_update(null,null);
  reset role;
  if exists(select from qamvio_private.dispatch_position where dispatch_position.rider=(select user_id from public.riders where zone_id=zone)) then raise exception 'Opt out retained'; end if;
  set local role authenticated;
  perform public.qm_dispatch_update(34,70);
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  perform public.qm_control_center('discount',prod,'{"current":100,"price":80}');
  perform public.qm_control_center('restore',prod,'{"current":80}');
  perform public.qm_control_center('visibility',prod,'{"current":100,"show":false}');
  perform public.qm_control_center('notice',buyer,'{"title":"test","body":"Hello"}');
  perform public.qm_control_center('shop_gps',shop,'{"lat":34,"lng":70}');
  perform set_config('request.jwt.claim.sub',rider::text,true);
  perform public.qm_rider_set_availability(false);
  if public.qm_dispatch_update(34,70) then raise exception 'Offline accepted'; end if;
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  if exists(select from jsonb_array_elements(public.qm_control_center('fleet')) x where x->>'id'=rider::text and x->>'lat' is not null) then raise exception 'Offline GPS'; end if;
  perform set_config('request.jwt.claim.sub',rider::text,true);
  perform public.qm_rider_set_availability(true);
  perform set_config('request.jwt.claim.sub',admin_user::text,true);
  perform public.qm_control_center('assign',ord,jsonb_build_object('rider',rider));
  begin
    perform public.qm_control_center('assign',ord,jsonb_build_object('rider',rider));
    raise exception 'Double assignment';
  exception when raise_exception then if sqlerrm<>'Assignment changed' then raise; end if; end;
  reset role;
  update public.deliveries set rider_id=null where id=delivery;
  set local role authenticated;
  perform public.qm_control_center('cancel',ord,'{"body":"test"}');
  reset role;
  if not exists(select from public.orders where id=ord and status='cancelled') then raise exception 'cancel failed'; end if;
end $test$;
select extensions.pass('Admin operations, private GPS, offline removal, exclusive assignment and cancellation');
select * from extensions.finish();
rollback;
