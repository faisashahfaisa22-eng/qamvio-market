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
  friend uuid := gen_random_uuid();
  invite uuid;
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
  INSERT INTO auth.users(id) VALUES(friend);
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',friend::text,true);
  invite := (public.qm_buyer_rewards()->>'code')::uuid;
  BEGIN
    PERFORM public.qm_buyer_rewards(invite);
    RAISE EXCEPTION 'Self invitation accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invite not eligible' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  IF public.qm_buyer_rewards(invite)->>'eligible' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'Invite not linked';
  END IF;
  BEGIN
    PERFORM public.qm_buyer_rewards(invite);
    RAISE EXCEPTION 'Repeat invitation accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Invite not eligible' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',seller::text,true);
  BEGIN
    UPDATE public.products SET regular_price=500,price=75 WHERE id=prod;
    RAISE EXCEPTION 'Invalid discount was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF sqlerrm <> 'Offer must use the previous selling price' THEN RAISE; END IF;
  END;
  UPDATE public.products SET regular_price=100,price=75 WHERE id=prod;
  IF NOT FOUND THEN RAISE EXCEPTION 'Seller cannot discount own item'; END IF;
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  BEGIN
    PERFORM public.qm_place_quoted_order(shop,addr,jsonb_build_array(jsonb_build_object(
      'product_id',prod,'qty',1,'expected_price',50)));
    RAISE EXCEPTION 'Old price accepted';
  EXCEPTION WHEN raise_exception THEN
    IF sqlerrm <> 'Price changed' THEN RAISE; END IF;
  END;
  IF (SELECT stock_qty FROM public.products WHERE id=prod) IS DISTINCT FROM 5::numeric THEN
    RAISE EXCEPTION 'Wrong stock after rollback';
  END IF;
  SELECT order_id INTO ord FROM public.qm_place_quoted_order(shop,addr,jsonb_build_array(
     jsonb_build_object('product_id',prod,'qty',1,'expected_price',75))) WHERE subtotal=75;
  IF ord IS NULL THEN RAISE EXCEPTION 'Wrong order price'; END IF;
  BEGIN
    PERFORM public.qm_buyer_submit_review(ord,5,'Test');
    RAISE EXCEPTION 'Early review accepted';
  EXCEPTION WHEN raise_exception THEN
    IF sqlerrm <> 'Only your delivered orders can be reviewed' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',seller::text,true);
  UPDATE public.products SET price=100, regular_price=null WHERE id=prod;
  IF NOT FOUND THEN RAISE EXCEPTION 'Restore failed'; END IF;
  UPDATE public.products SET regular_price=100,price=80,offer_ends_at=now()+interval '1 hour'
    WHERE id=prod;
  RESET ROLE;
  ALTER TABLE public.products DISABLE TRIGGER timed_offer;
  UPDATE public.products SET offer_ends_at=now()-interval '1 second' WHERE id=prod;
  ALTER TABLE public.products ENABLE TRIGGER timed_offer;
  BEGIN
    INSERT INTO public.order_items(order_id,product_id,product_name,unit,unit_price,qty,line_total)
      VALUES(ord,prod,'expired','piece',80,1,80);
    RAISE EXCEPTION 'Expired sale accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Price changed' THEN RAISE; END IF;
  END;
  PERFORM qamvio_private.restore_expired_prices();
  IF NOT EXISTS (SELECT FROM public.products WHERE id=prod AND price=100 AND regular_price IS NULL
      AND offer_ends_at IS NULL) THEN RAISE EXCEPTION 'Sale did not expire'; END IF;
END;
$test$;
SELECT extensions.pass('Discount, price validation, review eligibility and restoration');
SELECT * FROM extensions.finish();
ROLLBACK;
