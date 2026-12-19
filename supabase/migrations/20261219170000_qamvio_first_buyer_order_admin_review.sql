-- QAMVIO: require manual Admin review for each buyer's first order.
-- This migration is for local/CI validation first. Do not deploy to production
-- until the database workflow and manual acceptance checks pass.

ALTER TABLE public.addresses
  ADD COLUMN IF NOT EXISTS contact_phone text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.addresses'::regclass
      AND conname='addresses_contact_phone_e164_check'
  ) THEN
    ALTER TABLE public.addresses
      ADD CONSTRAINT addresses_contact_phone_e164_check
      CHECK (contact_phone IS NULL OR contact_phone ~ '^\+[1-9][0-9]{1,14}$');
  END IF;
END;
$$;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS admin_review_status text NOT NULL DEFAULT 'not_required',
  ADD COLUMN IF NOT EXISTS admin_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS admin_reviewed_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS admin_review_note text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.orders'::regclass
      AND conname='orders_admin_review_status_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_admin_review_status_check
      CHECK (admin_review_status IN ('not_required','pending','approved','rejected'));
  END IF;
END;
$$;

CREATE INDEX IF NOT EXISTS idx_orders_admin_review_status
  ON public.orders(admin_review_status, placed_at DESC)
  WHERE admin_review_status='pending';

CREATE TABLE IF NOT EXISTS public.buyer_first_order_reviews (
  buyer_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE RESTRICT,
  first_order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  status text NOT NULL CHECK (status IN ('pending','approved','rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  reviewed_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
  review_note text
);

CREATE INDEX IF NOT EXISTS idx_buyer_first_order_reviews_status
  ON public.buyer_first_order_reviews(status, created_at DESC);

-- Existing buyers with order history are grandfathered in. Only accounts
-- with no order history at migration time enter the manual first-order queue.
INSERT INTO public.buyer_first_order_reviews(
  buyer_id,first_order_id,status,created_at,updated_at,reviewed_at,review_note
)
SELECT DISTINCT ON (o.buyer_id)
  o.buyer_id,o.id,'approved',now(),now(),now(),
  'Existing order history before first-order review was enabled.'
FROM public.orders o
ORDER BY o.buyer_id,o.placed_at,o.id
ON CONFLICT (buyer_id) DO NOTHING;

ALTER TABLE public.buyer_first_order_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.buyer_first_order_reviews FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.prepare_first_order_review()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_review_status text;
  v_contact_phone text;
BEGIN
  -- A reachable contact number is required for manual verification. This is
  -- a customer-supplied number, not an SMS-verified identity.
  SELECT a.contact_phone INTO v_contact_phone
  FROM public.addresses a
  WHERE a.id=NEW.address_id AND a.user_id=NEW.buyer_id;
  IF NOT FOUND OR v_contact_phone IS NULL OR btrim(v_contact_phone)='' THEN
    RAISE EXCEPTION 'A customer contact phone number is required for order verification';
  END IF;

  -- Serialize simultaneous first-order attempts by this buyer.
  PERFORM 1 FROM public.users u WHERE u.id=NEW.buyer_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Buyer account not found'; END IF;

  SELECT r.status INTO v_review_status
  FROM public.buyer_first_order_reviews r
  WHERE r.buyer_id=NEW.buyer_id
  FOR UPDATE;

  IF NOT FOUND THEN
    NEW.admin_review_status := 'pending';
  ELSIF v_review_status='pending' THEN
    RAISE EXCEPTION 'Your first order is waiting for Admin approval';
  ELSIF v_review_status='rejected' THEN
    NEW.admin_review_status := 'pending';
  ELSE
    NEW.admin_review_status := 'not_required';
  END IF;

  NEW.admin_reviewed_at := NULL;
  NEW.admin_reviewed_by := NULL;
  NEW.admin_review_note := NULL;

  IF NEW.admin_review_status='pending' AND NEW.status<>'placed' THEN
    RAISE EXCEPTION 'A first order must start in placed status';
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.prepare_first_order_review() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.record_first_order_review()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.admin_review_status='pending' THEN
    INSERT INTO public.buyer_first_order_reviews(
      buyer_id,first_order_id,status
    ) VALUES (NEW.buyer_id,NEW.id,'pending')
    ON CONFLICT (buyer_id) DO UPDATE
      SET first_order_id=EXCLUDED.first_order_id,
          status='pending',
          updated_at=now(),
          reviewed_at=NULL,
          reviewed_by=NULL,
          review_note=NULL
      WHERE public.buyer_first_order_reviews.status='rejected';

    INSERT INTO public.notifications(user_id,title,body)
    SELECT ur.user_id,'First order needs approval',
           'Buyer '||NEW.buyer_id::text||' placed first order '||NEW.order_no||'. Review it before seller processing.'
    FROM public.user_roles ur
    WHERE ur.role='admin';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.record_first_order_review() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.guard_first_order_review_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.admin_review_status IS DISTINCT FROM OLD.admin_review_status
     OR NEW.admin_reviewed_at IS DISTINCT FROM OLD.admin_reviewed_at
     OR NEW.admin_reviewed_by IS DISTINCT FROM OLD.admin_reviewed_by
     OR NEW.admin_review_note IS DISTINCT FROM OLD.admin_review_note THEN
    IF NOT qamvio_private.is_admin() THEN
      RAISE EXCEPTION 'Only an administrator can change first-order review fields';
    END IF;
  END IF;

  IF OLD.admin_review_status='pending'
     AND NEW.admin_review_status='pending'
     AND NEW.status IS DISTINCT FROM OLD.status
     AND NEW.status<>'cancelled' THEN
    RAISE EXCEPTION 'First order must be approved by Admin before seller processing';
  END IF;

  -- If the buyer cancels while waiting, release the review slot so the buyer
  -- can place a new first-order attempt that will again require Admin review.
  IF OLD.admin_review_status='pending'
     AND NEW.status='cancelled'
     AND NEW.admin_review_status='pending' THEN
    NEW.admin_review_status := 'rejected';
    NEW.admin_reviewed_at := now();
    NEW.admin_reviewed_by := NULL;
    NEW.admin_review_note := coalesce(
      nullif(btrim(NEW.cancel_reason),''),
      'Buyer cancelled before Admin review'
    );
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.guard_first_order_review_update() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.sync_first_order_review_decision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.admin_review_status='pending'
     AND NEW.admin_review_status IN ('approved','rejected') THEN
    UPDATE public.buyer_first_order_reviews
    SET status=NEW.admin_review_status,
        updated_at=now(),
        reviewed_at=NEW.admin_reviewed_at,
        reviewed_by=NEW.admin_reviewed_by,
        review_note=NEW.admin_review_note
    WHERE buyer_id=NEW.buyer_id
      AND first_order_id=NEW.id
      AND status='pending';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.sync_first_order_review_decision() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.guard_first_order_delivery()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_review_status text;
BEGIN
  SELECT o.admin_review_status INTO v_review_status
  FROM public.orders o
  WHERE o.id=NEW.order_id;

  IF v_review_status='pending'
     AND (NEW.rider_id IS NOT NULL OR NEW.status IN ('picked_up','delivered')) THEN
    RAISE EXCEPTION 'First order requires Admin approval before Rider assignment';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.guard_first_order_delivery() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS qm_prepare_first_order_review ON public.orders;
CREATE TRIGGER qm_prepare_first_order_review
BEFORE INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION qamvio_private.prepare_first_order_review();

DROP TRIGGER IF EXISTS qm_record_first_order_review ON public.orders;
CREATE TRIGGER qm_record_first_order_review
AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION qamvio_private.record_first_order_review();

DROP TRIGGER IF EXISTS qm_guard_first_order_review_update ON public.orders;
CREATE TRIGGER qm_guard_first_order_review_update
BEFORE UPDATE ON public.orders
FOR EACH ROW EXECUTE FUNCTION qamvio_private.guard_first_order_review_update();

DROP TRIGGER IF EXISTS qm_sync_first_order_review_decision ON public.orders;
CREATE TRIGGER qm_sync_first_order_review_decision
AFTER UPDATE OF admin_review_status ON public.orders
FOR EACH ROW EXECUTE FUNCTION qamvio_private.sync_first_order_review_decision();

DROP TRIGGER IF EXISTS qm_guard_first_order_delivery ON public.deliveries;
CREATE TRIGGER qm_guard_first_order_delivery
BEFORE INSERT OR UPDATE OF rider_id,status ON public.deliveries
FOR EACH ROW EXECUTE FUNCTION qamvio_private.guard_first_order_delivery();

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_first_order_reviews(
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  order_id uuid,
  order_no text,
  buyer_id uuid,
  buyer_name text,
  buyer_phone text,
  shop_name text,
  delivery_province text,
  delivery_district text,
  delivery_street text,
  subtotal bigint,
  delivery_fee bigint,
  total bigint,
  placed_at timestamptz,
  note text,
  items jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN
    RAISE EXCEPTION 'Invalid pagination';
  END IF;

  RETURN QUERY
  SELECT o.id,o.order_no,o.buyer_id,u.full_name,
         coalesce(a.contact_phone,u.phone),s.name,
         o.delivery_province,o.delivery_district,o.delivery_street,
         o.subtotal,o.delivery_fee,o.total,o.placed_at,o.note,
         coalesce((
           SELECT jsonb_agg(jsonb_build_object(
             'product_name',oi.product_name,
             'qty',oi.qty,
             'unit_price',oi.unit_price,
             'line_total',oi.line_total
           ) ORDER BY oi.created_at)
           FROM public.order_items oi
           WHERE oi.order_id=o.id
         ),'[]'::jsonb)
  FROM public.buyer_first_order_reviews r
  JOIN public.orders o ON o.id=r.first_order_id
  JOIN public.users u ON u.id=r.buyer_id
  JOIN public.shops s ON s.id=o.shop_id
  LEFT JOIN public.addresses a ON a.id=o.address_id
  WHERE r.status='pending'
    AND o.admin_review_status='pending'
  ORDER BY r.created_at,o.placed_at
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_first_order_reviews(integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_first_order_reviews(integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_first_order_reviews(
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  order_id uuid,
  order_no text,
  buyer_id uuid,
  buyer_name text,
  buyer_phone text,
  shop_name text,
  delivery_province text,
  delivery_district text,
  delivery_street text,
  subtotal bigint,
  delivery_fee bigint,
  total bigint,
  placed_at timestamptz,
  note text,
  items jsonb
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_first_order_reviews(p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_first_order_reviews(integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_first_order_reviews(integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_decide_first_order(
  p_order_id uuid,
  p_decision text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_review public.buyer_first_order_reviews%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_shop_owner uuid;
  v_reason text;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF p_decision NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Decision must be approved or rejected';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id=p_order_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Order not found'; END IF;

  SELECT * INTO v_review
  FROM public.buyer_first_order_reviews
  WHERE buyer_id=v_order.buyer_id
    AND first_order_id=v_order.id
  FOR UPDATE;
  IF NOT FOUND OR v_review.status<>'pending'
     OR v_order.admin_review_status<>'pending' THEN
    RAISE EXCEPTION 'First order is no longer awaiting Admin review';
  END IF;

  SELECT owner_id INTO v_shop_owner
  FROM public.shops WHERE id=v_order.shop_id;

  IF p_decision='approved' THEN
    UPDATE public.orders
    SET admin_review_status='approved',
        admin_reviewed_at=now(),
        admin_reviewed_by=auth.uid(),
        admin_review_note=nullif(btrim(p_note),'')
    WHERE id=v_order.id;

    INSERT INTO public.notifications(user_id,title,body)
    VALUES
      (v_order.buyer_id,'First order approved',
       'Your first order '||v_order.order_no||' was approved and can now be processed.'),
      (v_shop_owner,'Order approved by Admin',
       'First order '||v_order.order_no||' has been approved and can now be processed.');

    PERFORM qamvio_private.write_admin_audit(
      'first_order_approved','orders',v_order.id,
      jsonb_build_object('admin_review_status','pending'),
      jsonb_build_object('admin_review_status','approved','note',nullif(btrim(p_note),''))
    );
    RETURN 'approved';
  END IF;

  v_reason := coalesce(nullif(btrim(p_note),''),'First order was not approved by Admin');

  PERFORM set_config('app.movement_type','cancel_restock',true);
  PERFORM set_config('app.order_id',v_order.id::text,true);
  PERFORM set_config('app.movement_note','Stock returned after first-order rejection',true);

  UPDATE public.products p
  SET stock_qty=p.stock_qty+oi.qty
  FROM public.order_items oi
  WHERE oi.order_id=v_order.id AND oi.product_id=p.id;

  UPDATE public.orders
  SET status='cancelled',
      cancel_reason=v_reason,
      cancelled_by=auth.uid(),
      admin_review_status='rejected',
      admin_reviewed_at=now(),
      admin_reviewed_by=auth.uid(),
      admin_review_note=v_reason
  WHERE id=v_order.id;

  UPDATE public.deliveries
  SET status='failed'
  WHERE order_id=v_order.id
    AND status IN ('assigned','picked_up');

  UPDATE public.payments
  SET status='failed',updated_at=now()
  WHERE order_id=v_order.id AND status='pending';

  INSERT INTO public.order_status_history(order_id,status,changed_by,note)
  VALUES (v_order.id,'cancelled',auth.uid(),v_reason);

  INSERT INTO public.notifications(user_id,title,body)
  VALUES
    (v_order.buyer_id,'First order not approved',
     'Your first order '||v_order.order_no||' was not approved. Please contact QAMVIO support.'),
    (v_shop_owner,'First order rejected by Admin',
     'First order '||v_order.order_no||' was rejected and will not be processed.');

  PERFORM qamvio_private.write_admin_audit(
    'first_order_rejected','orders',v_order.id,
    jsonb_build_object('admin_review_status','pending'),
    jsonb_build_object('admin_review_status','rejected','reason',v_reason)
  );
  RETURN 'rejected';
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_decide_first_order(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_decide_first_order(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_decide_first_order(
  p_order_id uuid,
  p_decision text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_decide_first_order(p_order_id,p_decision,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_decide_first_order(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_decide_first_order(uuid,text,text) TO authenticated;

NOTIFY pgrst, 'reload schema';
