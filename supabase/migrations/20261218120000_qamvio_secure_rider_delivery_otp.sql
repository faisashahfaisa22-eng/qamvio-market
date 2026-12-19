-- Secure Rider delivery OTP. Secrets are generated in Supabase Vault and never
-- committed to source control. Delivery completion remains fail-closed until
-- this migration is applied and the client uses qm_rider_complete_delivery.
DO $$
BEGIN
  IF to_regprocedure('vault.create_secret(text,text,text,uuid)') IS NULL
     OR to_regclass('vault.decrypted_secrets') IS NULL THEN
    RAISE EXCEPTION 'Supabase Vault is required for Rider OTP; enable Vault before applying this migration';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM vault.decrypted_secrets
    WHERE name = 'qamvio_rider_otp_hmac_secret'
  ) THEN
    PERFORM vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'qamvio_rider_otp_hmac_secret',
      'HMAC secret for Qamvio Rider delivery OTP derivation'
    );
  END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS qamvio_private.delivery_otp_state (
  delivery_id uuid PRIMARY KEY REFERENCES public.deliveries(id) ON DELETE CASCADE,
  buyer_id uuid NOT NULL REFERENCES public.users(id),
  rider_id uuid NOT NULL REFERENCES public.users(id),
  nonce bytea NOT NULL,
  expires_at timestamptz NOT NULL,
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
  issue_count integer NOT NULL DEFAULT 1 CHECK (issue_count BETWEEN 1 AND 4),
  last_issued_at timestamptz NOT NULL DEFAULT now(),
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE qamvio_private.delivery_otp_state ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON qamvio_private.delivery_otp_state FROM PUBLIC, anon, authenticated;
-- Keep existing schema USAGE grants: public invoker RPC wrappers call private SECURITY DEFINER functions.

CREATE OR REPLACE FUNCTION qamvio_private.delivery_otp_code(
  p_delivery_id uuid,
  p_nonce bytea
)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_secret text;
  v_mac bytea;
  v_number bigint;
BEGIN
  SELECT decrypted_secret INTO v_secret
  FROM vault.decrypted_secrets
  WHERE name = 'qamvio_rider_otp_hmac_secret'
  LIMIT 1;
  IF v_secret IS NULL OR length(v_secret) < 32 THEN
    RAISE EXCEPTION 'Rider OTP secret is not configured in Supabase Vault';
  END IF;

  v_mac := extensions.hmac(
    convert_to(p_delivery_id::text || ':' || encode(p_nonce,'hex'), 'UTF8'),
    convert_to(v_secret,'UTF8'),
    'sha256'
  );
  v_number :=
      (get_byte(v_mac,0)::bigint << 24)
    + (get_byte(v_mac,1)::bigint << 16)
    + (get_byte(v_mac,2)::bigint << 8)
    + get_byte(v_mac,3)::bigint;
  RETURN lpad((v_number % 1000000)::text, 6, '0');
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.delivery_otp_code(uuid,bytea) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.buyer_get_delivery_otp(p_delivery_id uuid)
RETURNS TABLE(otp text, expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_o public.orders%ROWTYPE;
  v_s qamvio_private.delivery_otp_state%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;

  SELECT * INTO v_d FROM public.deliveries WHERE id=p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery not found'; END IF;
  SELECT * INTO v_o FROM public.orders WHERE id=v_d.order_id FOR UPDATE;
  IF v_o.buyer_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Delivery not found';
  END IF;
  IF v_d.status <> 'picked_up' OR v_o.status <> 'out_for_delivery'
     OR v_d.rider_id IS NULL THEN
    RAISE EXCEPTION 'OTP is available only while the assigned Rider is delivering';
  END IF;

  SELECT * INTO v_s FROM qamvio_private.delivery_otp_state
  WHERE delivery_id=p_delivery_id FOR UPDATE;

  IF NOT FOUND THEN
    INSERT INTO qamvio_private.delivery_otp_state(
      delivery_id,buyer_id,rider_id,nonce,expires_at
    ) VALUES (
      p_delivery_id,v_o.buyer_id,v_d.rider_id,
      extensions.gen_random_bytes(32),now()+interval '12 hours'
    ) RETURNING * INTO v_s;
  ELSIF v_s.consumed_at IS NOT NULL OR v_s.expires_at <= now()
        OR v_s.rider_id IS DISTINCT FROM v_d.rider_id THEN
    RAISE EXCEPTION 'OTP is expired or no longer valid; request a new code';
  END IF;

  RETURN QUERY SELECT qamvio_private.delivery_otp_code(p_delivery_id,v_s.nonce),v_s.expires_at;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.buyer_get_delivery_otp(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.buyer_get_delivery_otp(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_buyer_get_delivery_otp(p_delivery_id uuid)
RETURNS TABLE(otp text, expires_at timestamptz)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$ SELECT * FROM qamvio_private.buyer_get_delivery_otp(p_delivery_id); $$;
REVOKE ALL ON FUNCTION public.qm_buyer_get_delivery_otp(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_buyer_get_delivery_otp(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.buyer_regenerate_delivery_otp(
  p_delivery_id uuid
)
RETURNS TABLE(otp text, expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_o public.orders%ROWTYPE;
  v_s qamvio_private.delivery_otp_state%ROWTYPE;
  v_new_cycle boolean := false;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;
  SELECT * INTO v_d FROM public.deliveries WHERE id=p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery not found'; END IF;
  SELECT * INTO v_o FROM public.orders WHERE id=v_d.order_id FOR UPDATE;
  IF v_o.buyer_id IS DISTINCT FROM auth.uid()
     OR v_d.status <> 'picked_up' OR v_o.status <> 'out_for_delivery'
     OR v_d.rider_id IS NULL THEN
    RAISE EXCEPTION 'Delivery is not eligible for OTP regeneration';
  END IF;
  SELECT * INTO v_s FROM qamvio_private.delivery_otp_state
  WHERE delivery_id=p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO qamvio_private.delivery_otp_state(
      delivery_id,buyer_id,rider_id,nonce,expires_at
    ) VALUES (
      p_delivery_id,v_o.buyer_id,v_d.rider_id,
      extensions.gen_random_bytes(32),now()+interval '12 hours'
    ) RETURNING * INTO v_s;
  ELSE
    -- A consumed code may be replaced only after the delivery has entered a
    -- fresh active pickup cycle (for example after failure/reassignment).
    -- A successfully delivered order is rejected above by its order/delivery state.
    v_new_cycle := v_s.consumed_at IS NOT NULL
                   OR v_s.rider_id IS DISTINCT FROM v_d.rider_id;
    IF NOT v_new_cycle THEN
      IF v_s.issue_count >= 4 THEN RAISE EXCEPTION 'OTP regeneration limit reached'; END IF;
      IF v_s.last_issued_at > now()-interval '60 seconds' THEN
        RAISE EXCEPTION 'Wait before requesting another OTP';
      END IF;
    END IF;
    UPDATE qamvio_private.delivery_otp_state
    SET nonce=extensions.gen_random_bytes(32),
        expires_at=now()+interval '12 hours',
        attempts=0,
        issue_count=CASE WHEN v_new_cycle THEN 1 ELSE issue_count+1 END,
        last_issued_at=now(),
        consumed_at=NULL,
        rider_id=v_d.rider_id,
        buyer_id=v_o.buyer_id
    WHERE delivery_id=p_delivery_id
    RETURNING * INTO v_s;
  END IF;
  RETURN QUERY SELECT qamvio_private.delivery_otp_code(p_delivery_id,v_s.nonce),v_s.expires_at;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.buyer_regenerate_delivery_otp(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.buyer_regenerate_delivery_otp(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_buyer_regenerate_delivery_otp(p_delivery_id uuid)
RETURNS TABLE(otp text, expires_at timestamptz)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$ SELECT * FROM qamvio_private.buyer_regenerate_delivery_otp(p_delivery_id); $$;
REVOKE ALL ON FUNCTION public.qm_buyer_regenerate_delivery_otp(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_buyer_regenerate_delivery_otp(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_complete_delivery(
  p_delivery_id uuid,
  p_otp text,
  p_cod_collected bigint,
  p_proof_path text DEFAULT NULL,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_o public.orders%ROWTYPE;
  v_s qamvio_private.delivery_otp_state%ROWTYPE;
  v_owner uuid;
  v_expected text;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;
  SELECT * INTO v_d FROM public.deliveries WHERE id=p_delivery_id FOR UPDATE;
  IF NOT FOUND OR v_d.rider_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Delivery is not assigned to this Rider';
  END IF;
  SELECT * INTO v_o FROM public.orders WHERE id=v_d.order_id FOR UPDATE;
  IF v_d.status <> 'picked_up' OR v_o.status <> 'out_for_delivery' THEN
    RAISE EXCEPTION 'Only active picked-up deliveries can be completed';
  END IF;
  SELECT * INTO v_s FROM qamvio_private.delivery_otp_state
  WHERE delivery_id=p_delivery_id FOR UPDATE;
  IF NOT FOUND OR v_s.consumed_at IS NOT NULL OR v_s.rider_id IS DISTINCT FROM auth.uid()
     OR v_s.buyer_id IS DISTINCT FROM v_o.buyer_id THEN
    RETURN 'otp_unavailable';
  END IF;
  IF v_s.expires_at <= now() THEN RETURN 'otp_expired'; END IF;
  IF v_s.attempts >= 5 THEN RETURN 'otp_locked'; END IF;
  IF p_otp IS NULL OR p_otp !~ '^[0-9]{6}$' THEN
    UPDATE qamvio_private.delivery_otp_state
    SET attempts=least(attempts+1,5)
    WHERE delivery_id=p_delivery_id;
    RETURN CASE WHEN v_s.attempts+1 >= 5 THEN 'otp_locked' ELSE 'otp_invalid' END;
  END IF;
  v_expected := qamvio_private.delivery_otp_code(p_delivery_id,v_s.nonce);
  IF p_otp <> v_expected THEN
    UPDATE qamvio_private.delivery_otp_state
    SET attempts=least(attempts+1,5)
    WHERE delivery_id=p_delivery_id;
    RETURN CASE WHEN v_s.attempts+1 >= 5 THEN 'otp_locked' ELSE 'otp_invalid' END;
  END IF;
  IF p_cod_collected IS NULL OR p_cod_collected <> v_d.cod_to_collect
     OR p_cod_collected <> v_o.total THEN
    RETURN 'cod_mismatch';
  END IF;
  IF p_proof_path IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM storage.objects
    WHERE bucket_id='delivery-proofs' AND name=p_proof_path
      AND owner_id=auth.uid()::text
  ) THEN
    RAISE EXCEPTION 'Delivery proof must be uploaded by this Rider';
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions
             WHERE order_id=v_o.id AND type='sale') THEN
    RAISE EXCEPTION 'Sale ledger already exists for this order';
  END IF;

  UPDATE qamvio_private.delivery_otp_state
  SET consumed_at=now()
  WHERE delivery_id=p_delivery_id;

  UPDATE public.deliveries
  SET status='delivered',cod_collected=p_cod_collected,
      delivered_at=now(),proof_photo_url=p_proof_path
  WHERE id=p_delivery_id;
  UPDATE public.orders
  SET status='delivered',payment_status='paid',delivered_at=now()
  WHERE id=v_o.id;
  UPDATE public.payments
  SET status='collected',updated_at=now()
  WHERE order_id=v_o.id AND status='pending';

  INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description)
  VALUES (v_o.shop_id,v_o.id,'sale',v_o.subtotal,'Seller merchandise sale credit');
  IF v_o.commission_amount>0 THEN
    INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description)
    VALUES (v_o.shop_id,v_o.id,'commission',-v_o.commission_amount,'Platform commission');
  END IF;
  INSERT INTO public.order_status_history(order_id,status,changed_by,note)
  VALUES (v_o.id,'delivered',auth.uid(),
          coalesce(nullif(btrim(p_note),''),'Customer OTP verified; COD collected'));
  UPDATE public.riders SET is_available=true WHERE user_id=auth.uid();
  SELECT owner_id INTO v_owner FROM public.shops WHERE id=v_o.shop_id;
  INSERT INTO public.notifications(user_id,title,body)
  VALUES
    (v_o.buyer_id,'Order delivered','Your order '||v_o.order_no||' has been delivered.'),
    (v_owner,'Order completed','Order '||v_o.order_no||' has been delivered and credited to your wallet.');
  RETURN 'delivered';
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_complete_delivery(uuid,text,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_complete_delivery(uuid,text,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_complete_delivery(
  p_delivery_id uuid,p_otp text,p_cod_collected bigint,
  p_proof_path text DEFAULT NULL,p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_complete_delivery(
    p_delivery_id,p_otp,p_cod_collected,p_proof_path,p_note
  );
$$;
REVOKE ALL ON FUNCTION public.qm_rider_complete_delivery(uuid,text,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_complete_delivery(uuid,text,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_reset_delivery_otp(
  p_delivery_id uuid,p_reason text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_o public.orders%ROWTYPE;
  v_s qamvio_private.delivery_otp_state%ROWTYPE;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF nullif(btrim(p_reason),'') IS NULL THEN RAISE EXCEPTION 'A reset reason is required'; END IF;
  SELECT * INTO v_d FROM public.deliveries WHERE id=p_delivery_id FOR UPDATE;
  IF NOT FOUND OR v_d.status <> 'picked_up' THEN
    RAISE EXCEPTION 'Only picked-up deliveries can have OTP reset';
  END IF;
  SELECT * INTO v_o FROM public.orders WHERE id=v_d.order_id FOR UPDATE;
  IF v_o.status <> 'out_for_delivery' THEN RAISE EXCEPTION 'Order is not out for delivery'; END IF;
  SELECT * INTO v_s FROM qamvio_private.delivery_otp_state
  WHERE delivery_id=p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO qamvio_private.delivery_otp_state(
      delivery_id,buyer_id,rider_id,nonce,expires_at
    ) VALUES (
      p_delivery_id,v_o.buyer_id,v_d.rider_id,
      extensions.gen_random_bytes(32),now()+interval '12 hours'
    );
  ELSE
    UPDATE qamvio_private.delivery_otp_state
    SET nonce=extensions.gen_random_bytes(32),expires_at=now()+interval '12 hours',
        attempts=0,issue_count=1,last_issued_at=now(),
        consumed_at=NULL,rider_id=v_d.rider_id,buyer_id=v_o.buyer_id
    WHERE delivery_id=p_delivery_id;
  END IF;
  PERFORM qamvio_private.write_admin_audit(
    'delivery_otp_reset','deliveries',p_delivery_id,
    jsonb_build_object('delivery_id',p_delivery_id,'attempts',v_s.attempts),
    jsonb_build_object('delivery_id',p_delivery_id,'reason',btrim(p_reason))
  );
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_reset_delivery_otp(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_reset_delivery_otp(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_reset_delivery_otp(p_delivery_id uuid,p_reason text)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$ SELECT qamvio_private.admin_reset_delivery_otp(p_delivery_id,p_reason); $$;
REVOKE ALL ON FUNCTION public.qm_admin_reset_delivery_otp(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_reset_delivery_otp(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.invalidate_delivery_otp()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.rider_id IS DISTINCT FROM OLD.rider_id
     OR NEW.status IN ('failed','delivered')
     OR NEW.status IS DISTINCT FROM OLD.status THEN
    UPDATE qamvio_private.delivery_otp_state
    SET consumed_at=coalesce(consumed_at,now())
    WHERE delivery_id=NEW.id;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.invalidate_delivery_otp() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS deliveries_invalidate_otp ON public.deliveries;
CREATE TRIGGER deliveries_invalidate_otp
AFTER UPDATE OF rider_id,status ON public.deliveries
FOR EACH ROW EXECUTE FUNCTION qamvio_private.invalidate_delivery_otp();

 THEN
    UPDATE qamvio_private.delivery_otp_state
    SET attempts=least(attempts+1,5)
    WHERE delivery_id=p_delivery_id;
    RETURN CASE WHEN v_s.attempts+1 >= 5 THEN 'otp_locked' ELSE 'otp_invalid' END;
  END IF;
  v_expected := qamvio_private.delivery_otp_code(p_delivery_id,v_s.nonce);
  IF p_otp <> v_expected THEN
    UPDATE qamvio_private.delivery_otp_state
    SET attempts=least(attempts+1,5)
    WHERE delivery_id=p_delivery_id;
    RETURN CASE WHEN v_s.attempts+1 >= 5 THEN 'otp_locked' ELSE 'otp_invalid' END;
  END IF;
  IF p_cod_collected IS NULL OR p_cod_collected <> v_d.cod_to_collect
     OR p_cod_collected <> v_o.total THEN
    RETURN 'cod_mismatch';
  END IF;
  IF p_proof_path IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM storage.objects
    WHERE bucket_id='delivery-proofs' AND name=p_proof_path
      AND owner_id=auth.uid()::text
  ) THEN
    RAISE EXCEPTION 'Delivery proof must be uploaded by this Rider';
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions
             WHERE order_id=v_o.id AND type='sale') THEN
    RAISE EXCEPTION 'Sale ledger already exists for this order';
  END IF;

  UPDATE qamvio_private.delivery_otp_state
  SET consumed_at=now()
  WHERE delivery_id=p_delivery_id;

  UPDATE public.deliveries
  SET status='delivered',cod_collected=p_cod_collected,
      delivered_at=now(),proof_photo_url=p_proof_path
  WHERE id=p_delivery_id;
  UPDATE public.orders
  SET status='delivered',payment_status='paid',delivered_at=now()
  WHERE id=v_o.id;
  UPDATE public.payments
  SET status='collected',updated_at=now()
  WHERE order_id=v_o.id AND status='pending';

  INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description)
  VALUES (v_o.shop_id,v_o.id,'sale',v_o.subtotal,'Seller merchandise sale credit');
  IF v_o.commission_amount>0 THEN
    INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description)
    VALUES (v_o.shop_id,v_o.id,'commission',-v_o.commission_amount,'Platform commission');
  END IF;
  INSERT INTO public.order_status_history(order_id,status,changed_by,note)
  VALUES (v_o.id,'delivered',auth.uid(),
          coalesce(nullif(btrim(p_note),''),'Customer OTP verified; COD collected'));
  UPDATE public.riders SET is_available=true WHERE user_id=auth.uid();
  SELECT owner_id INTO v_owner FROM public.shops WHERE id=v_o.shop_id;
  INSERT INTO public.notifications(user_id,title,body)
  VALUES
    (v_o.buyer_id,'Order delivered','Your order '||v_o.order_no||' has been delivered.'),
    (v_owner,'Order completed','Order '||v_o.order_no||' has been delivered and credited to your wallet.');
  RETURN 'delivered';
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_complete_delivery(uuid,text,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_complete_delivery(uuid,text,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_complete_delivery(
  p_delivery_id uuid,p_otp text,p_cod_collected bigint,
  p_proof_path text DEFAULT NULL,p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_complete_delivery(
    p_delivery_id,p_otp,p_cod_collected,p_proof_path,p_note
  );
$$;
REVOKE ALL ON FUNCTION public.qm_rider_complete_delivery(uuid,text,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_complete_delivery(uuid,text,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_reset_delivery_otp(
  p_delivery_id uuid,p_reason text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_o public.orders%ROWTYPE;
  v_s qamvio_private.delivery_otp_state%ROWTYPE;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF nullif(btrim(p_reason),'') IS NULL THEN RAISE EXCEPTION 'A reset reason is required'; END IF;
  SELECT * INTO v_d FROM public.deliveries WHERE id=p_delivery_id FOR UPDATE;
  IF NOT FOUND OR v_d.status <> 'picked_up' THEN
    RAISE EXCEPTION 'Only picked-up deliveries can have OTP reset';
  END IF;
  SELECT * INTO v_o FROM public.orders WHERE id=v_d.order_id FOR UPDATE;
  IF v_o.status <> 'out_for_delivery' THEN RAISE EXCEPTION 'Order is not out for delivery'; END IF;
  SELECT * INTO v_s FROM qamvio_private.delivery_otp_state
  WHERE delivery_id=p_delivery_id FOR UPDATE;
  IF NOT FOUND THEN
    INSERT INTO qamvio_private.delivery_otp_state(
      delivery_id,buyer_id,rider_id,nonce,expires_at
    ) VALUES (
      p_delivery_id,v_o.buyer_id,v_d.rider_id,
      extensions.gen_random_bytes(32),now()+interval '12 hours'
    );
  ELSE
    UPDATE qamvio_private.delivery_otp_state
    SET nonce=extensions.gen_random_bytes(32),expires_at=now()+interval '12 hours',
        attempts=0,issue_count=1,last_issued_at=now(),
        consumed_at=NULL,rider_id=v_d.rider_id,buyer_id=v_o.buyer_id
    WHERE delivery_id=p_delivery_id;
  END IF;
  PERFORM qamvio_private.write_admin_audit(
    'delivery_otp_reset','deliveries',p_delivery_id,
    jsonb_build_object('delivery_id',p_delivery_id,'attempts',v_s.attempts),
    jsonb_build_object('delivery_id',p_delivery_id,'reason',btrim(p_reason))
  );
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_reset_delivery_otp(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_reset_delivery_otp(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_reset_delivery_otp(p_delivery_id uuid,p_reason text)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$ SELECT qamvio_private.admin_reset_delivery_otp(p_delivery_id,p_reason); $$;
REVOKE ALL ON FUNCTION public.qm_admin_reset_delivery_otp(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_reset_delivery_otp(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.invalidate_delivery_otp()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.rider_id IS DISTINCT FROM OLD.rider_id
     OR NEW.status IN ('failed','delivered')
     OR NEW.status IS DISTINCT FROM OLD.status THEN
    UPDATE qamvio_private.delivery_otp_state
    SET consumed_at=coalesce(consumed_at,now())
    WHERE delivery_id=NEW.id;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.invalidate_delivery_otp() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS deliveries_invalidate_otp ON public.deliveries;
CREATE TRIGGER deliveries_invalidate_otp
AFTER UPDATE OF rider_id,status ON public.deliveries
FOR EACH ROW EXECUTE FUNCTION qamvio_private.invalidate_delivery_otp();

