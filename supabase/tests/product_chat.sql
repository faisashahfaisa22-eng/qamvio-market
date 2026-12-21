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
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  addr := (public.qm_product_chat('open',prod)#>>'{}')::uuid;
  PERFORM public.qm_product_chat('send',addr,'hello');
  PERFORM set_config('request.jwt.claim.sub',rider::text,true);
  IF qamvio_private.chat_member(addr) OR public.qm_product_chat('inbox') <> '[]'::jsonb THEN RAISE EXCEPTION 'room leaked'; END IF;
  FOREACH code IN ARRAY ARRAY['read','send','older'] LOOP
    BEGIN
      PERFORM public.qm_product_chat(code,addr,'bad');
      RAISE EXCEPTION 'stranger access';
    EXCEPTION WHEN raise_exception THEN IF sqlerrm <> 'Unavailable' THEN RAISE; END IF; END;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub',seller::text,true);
  IF public.qm_product_chat('badge',as_seller=>true) <> 'true'::jsonb THEN RAISE EXCEPTION 'missing badge'; END IF;
  IF public.qm_product_chat('read',addr)#>>'{messages,0,body}' IS DISTINCT FROM 'hello' THEN RAISE EXCEPTION 'missing message'; END IF;
  PERFORM public.qm_product_chat('read',addr,cursor_id=>1000000000);
  PERFORM public.qm_product_chat('send',addr,'reply');
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  IF public.qm_product_chat('read',addr)#>>'{messages,1,seen}' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'receipt'; END IF;
  IF public.qm_product_chat('inbox')#>>'{0,preview}' IS DISTINCT FROM 'reply' THEN RAISE EXCEPTION 'inbox'; END IF;
  RESET ROLE;
END $test$;
SELECT extensions.pass('Product chat is private and supports replies and receipts');
SELECT * FROM extensions.finish();
ROLLBACK;
