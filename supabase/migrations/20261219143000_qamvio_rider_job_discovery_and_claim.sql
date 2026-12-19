-- QAMVIO: secure Rider job discovery and atomic claiming.
-- This migration supplies the two RPCs already called by rider_app/lib/main.dart.
-- Claims are serialized on the order and rider rows to prevent double assignment.

CREATE OR REPLACE FUNCTION qamvio_private.rider_available_jobs()
RETURNS TABLE (
  order_id uuid,
  order_no text,
  district text,
  delivery_fee bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rider public.riders%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL
     OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;

  SELECT * INTO v_rider
  FROM public.riders
  WHERE user_id = auth.uid();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider profile not found';
  END IF;

  IF NOT v_rider.is_available OR EXISTS (
    SELECT 1
    FROM public.deliveries d
    WHERE d.rider_id = auth.uid()
      AND d.status IN ('assigned','picked_up')
  ) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT o.id, o.order_no, o.delivery_district, o.delivery_fee
  FROM public.deliveries d
  JOIN public.orders o ON o.id = d.order_id
  WHERE d.rider_id IS NULL
    AND d.status = 'assigned'
    AND o.status = 'ready'
    AND o.delivery_zone_id = v_rider.zone_id
  ORDER BY o.placed_at ASC;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_available_jobs() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_available_jobs() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_available_jobs()
RETURNS TABLE (
  order_id uuid,
  order_no text,
  district text,
  delivery_fee bigint
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.rider_available_jobs();
$$;
REVOKE ALL ON FUNCTION public.qm_rider_available_jobs() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_available_jobs() TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_claim_job(p_order_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rider public.riders%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL
     OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;

  IF p_order_id IS NULL THEN
    RAISE EXCEPTION 'Order is required';
  END IF;

  -- Serialize claims made by this rider, including attempts on different orders.
  SELECT * INTO v_rider
  FROM public.riders
  WHERE user_id = auth.uid()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider profile not found';
  END IF;
  IF NOT v_rider.is_available THEN
    RAISE EXCEPTION 'Rider must be online and available to accept a delivery';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.deliveries
    WHERE rider_id = auth.uid()
      AND status IN ('assigned','picked_up')
  ) THEN
    RAISE EXCEPTION 'Complete or reassign your active delivery before accepting another';
  END IF;

  -- Serialize different riders competing for the same order.
  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.status <> 'ready' THEN
    RAISE EXCEPTION 'Only ready orders can be claimed';
  END IF;
  IF v_order.delivery_zone_id <> v_rider.zone_id THEN
    RAISE EXCEPTION 'Order is outside your assigned delivery zone';
  END IF;

  SELECT * INTO v_delivery
  FROM public.deliveries
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_delivery.status <> 'assigned'
     OR v_delivery.rider_id IS NOT NULL THEN
    RAISE EXCEPTION 'This delivery has already been claimed or is unavailable';
  END IF;

  UPDATE public.deliveries
  SET rider_id = auth.uid(),
      status = 'assigned',
      cod_to_collect = v_order.total,
      cod_collected = 0,
      settlement_id = NULL,
      picked_up_at = NULL,
      delivered_at = NULL,
      proof_photo_url = NULL
  WHERE id = v_delivery.id;

  UPDATE public.riders
  SET is_available = false
  WHERE user_id = auth.uid();

  INSERT INTO public.notifications(user_id, title, body)
  VALUES
    (auth.uid(), 'Delivery accepted', 'You accepted order ' || v_order.order_no || '.'),
    (v_order.buyer_id, 'Rider assigned', 'A rider has accepted your order ' || v_order.order_no || '.');

  RETURN v_delivery.id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_claim_job(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_claim_job(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_claim_job(p_order_id uuid)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_claim_job(p_order_id);
$$;
REVOKE ALL ON FUNCTION public.qm_rider_claim_job(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_claim_job(uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';
