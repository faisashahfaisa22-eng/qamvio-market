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
  code text;
  result text;
  request_id uuid;
BEGIN
  INSERT INTO auth.users(id) VALUES (buyer),(rider),(admin_user),(seller);
  INSERT INTO public.user_roles(user_id,role)
    VALUES (rider,'rider'),(admin_user,'admin'),(seller,'seller');
  INSERT INTO public.delivery_zones(id,name,province,district)
    VALUES (zone,'Test','CI',zone::text);
  INSERT INTO public.riders(user_id,zone_id,is_available,last_seen_at) VALUES (rider,zone,true,now());
  INSERT INTO public.shops(id,owner_id,name,district,status,approved_by,approved_at)
    VALUES (shop,seller,'Test shop',zone::text,'approved',admin_user,now());
  INSERT INTO public.orders(id,buyer_id,shop_id,delivery_zone_id,delivery_province,
    delivery_district,delivery_street,status,subtotal,total,commission_pct,commission_amount)
    VALUES (ord,buyer,shop,zone,'CI',zone::text,'Test street','ready',500,500,5,25);
  INSERT INTO public.payments(order_id,amount) VALUES (ord,500);
  INSERT INTO public.deliveries(id,order_id,cod_to_collect) VALUES (delivery,ord,500);

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',rider::text,true);
  IF NOT EXISTS (SELECT 1 FROM public.qm_rider_available_jobs() WHERE order_id=ord)
     THEN RAISE EXCEPTION 'Ready job missing'; END IF;
  IF public.qm_rider_claim_job(ord) IS DISTINCT FROM delivery THEN
    RAISE EXCEPTION 'Claim failed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.qm_rider_order_details_v2()
      WHERE delivery_id=delivery AND cod_to_collect=500 AND delivery_status='assigned')
    THEN RAISE EXCEPTION 'COD job missing'; END IF;
  IF public.qm_rider_report_location(delivery,34.4,70.4) IS DISTINCT FROM 'not_active'
    THEN RAISE EXCEPTION 'Location allowed before pickup'; END IF;
  IF public.qm_rider_update_delivery(delivery,'picked_up') IS DISTINCT FROM 'picked_up'
    THEN RAISE EXCEPTION 'Pickup failed'; END IF;
  IF public.qm_rider_report_location(delivery,34.4,70.4) IS DISTINCT FROM 'ok'
    OR public.qm_rider_report_location(delivery,0,0) IS DISTINCT FROM 'out_of_range'
    THEN RAISE EXCEPTION 'Location upload or bounds check failed'; END IF;
  IF public.qm_rider_report_location(delivery,34.5,70.4) IS DISTINCT FROM 'too_frequent'
    THEN RAISE EXCEPTION 'Location rate limit failed'; END IF;
  BEGIN
    PERFORM public.qm_buyer_get_rider_location(delivery);
    RAISE EXCEPTION 'Non-owner could read location';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Delivery not found' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.qm_buyer_get_delivery_otp(delivery);
    RAISE EXCEPTION 'Non-owner could read OTP';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Delivery not found' THEN RAISE; END IF;
  END;

  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  IF (public.qm_buyer_get_rider_location(delivery)->>'status') IS DISTINCT FROM 'live'
    THEN RAISE EXCEPTION 'Buyer cannot track active delivery'; END IF;
  PERFORM d.id,d.status,d.picked_up_at,d.delivered_at,h.status,h.at,p.method,p.status,p.amount
    FROM public.deliveries d JOIN public.order_status_history h ON h.order_id=d.order_id
    JOIN public.payments p ON p.order_id=d.order_id
    WHERE d.id=delivery AND d.status='picked_up';
  IF NOT FOUND THEN RAISE EXCEPTION 'Buyer tracking unavailable'; END IF;
  SELECT otp INTO STRICT code FROM public.qm_buyer_get_delivery_otp(delivery);
  IF code IS NULL OR code !~ '^[0-9]{6}$' THEN RAISE EXCEPTION 'Invalid OTP format'; END IF;
  BEGIN
    PERFORM public.qm_admin_reset_delivery_otp(delivery,'test');
    RAISE EXCEPTION 'Buyer could perform admin reset';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Administrator permission required' THEN RAISE; END IF;
  END;
  RESET ROLE;
  UPDATE qamvio_private.delivery_otp_state SET expires_at=now()-interval '1 second',
    last_issued_at=now()-interval '13 hours' WHERE delivery_id=delivery;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',rider::text,true);
  IF public.qm_rider_complete_delivery(delivery,code,500) IS DISTINCT FROM 'otp_expired'
    THEN RAISE EXCEPTION 'Expired OTP not rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  SELECT otp INTO STRICT code FROM public.qm_buyer_regenerate_delivery_otp(delivery);
  BEGIN
    PERFORM public.qm_buyer_regenerate_delivery_otp(delivery);
    RAISE EXCEPTION 'Cooldown missing';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Wait before requesting another OTP' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',rider::text,true);
  FOR i IN 1..5 LOOP
    result := public.qm_rider_complete_delivery(delivery,
      CASE WHEN i=1 THEN 'bad' ELSE lpad(((code::int+1)%1000000)::text,6,'0') END,500);
    IF result IS DISTINCT FROM (CASE WHEN i=5 THEN 'otp_locked' ELSE 'otp_invalid' END)
      THEN RAISE EXCEPTION 'Wrong attempt result at %',i; END IF;
  END LOOP;
  IF public.qm_rider_complete_delivery(delivery,code,500) IS DISTINCT FROM 'otp_locked'
    THEN RAISE EXCEPTION 'Lockout failed'; END IF;
  PERFORM set_config('request.jwt.claim.sub',admin_user::text,true);
  IF public.qm_admin_reset_delivery_otp(delivery,'CI lockout reset') IS NOT TRUE
    THEN RAISE EXCEPTION 'Reset failed'; END IF;
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  SELECT otp INTO STRICT code FROM public.qm_buyer_get_delivery_otp(delivery);
  PERFORM set_config('request.jwt.claim.sub',rider::text,true);
  IF public.qm_rider_complete_delivery(delivery,code,499) IS DISTINCT FROM 'cod_mismatch'
    THEN RAISE EXCEPTION 'Incorrect COD accepted'; END IF;
  IF public.qm_rider_complete_delivery(delivery,code,500) IS DISTINCT FROM 'delivered'
    THEN RAISE EXCEPTION 'Completion failed'; END IF;
  BEGIN
    PERFORM public.qm_rider_complete_delivery(delivery,code,500);
    RAISE EXCEPTION 'Replay accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Only active picked-up deliveries can be completed' THEN RAISE; END IF;
  END;
  PERFORM set_config('request.jwt.claim.sub',buyer::text,true);
  IF (public.qm_buyer_rewards()->>'orders')::int <> 1 THEN
    RAISE EXCEPTION 'Delivered order did not earn a point';
  END IF;
  request_id := public.qm_buyer_request_refund(ord,300,'Damaged item');
  IF NOT EXISTS (SELECT FROM public.refunds WHERE id=request_id AND status='requested')
    THEN RAISE EXCEPTION 'Missing refund request'; END IF;
  BEGIN
    PERFORM public.qm_buyer_request_refund(ord,201,'Too much');
    RAISE EXCEPTION 'Refund cap failed';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Refund exceeds the remaining refundable merchandise amount' THEN RAISE; END IF;
  END;
  RESET ROLE;
  IF EXISTS (SELECT 1 FROM qamvio_private.rider_live_location WHERE delivery_id=delivery)
    THEN RAISE EXCEPTION 'Completed delivery kept location'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_audit_logs WHERE actor_id=admin_user
      AND action='delivery_otp_reset' AND entity_id=delivery)
    OR NOT EXISTS (SELECT 1 FROM public.payments WHERE order_id=ord AND status='collected')
    OR (SELECT count(*) FROM public.wallet_transactions WHERE order_id=ord AND type='sale') <> 1
    THEN RAISE EXCEPTION 'Audit, payment or sale mismatch'; END IF;
END;
$test$;
SELECT extensions.pass('Buyer, Rider and Admin COD delivery lifecycle with expiry, reset and replay protection');
SELECT * FROM extensions.finish();
ROLLBACK;
