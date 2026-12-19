-- QAMVIO Rider presence monitoring.
-- A rider is counted online only while the app sends recent heartbeats.
-- No production deployment is performed by this change.

ALTER TABLE public.riders
  ADD COLUMN IF NOT EXISTS last_seen_at timestamptz;

ALTER TABLE public.riders
  ALTER COLUMN is_available SET DEFAULT false;

CREATE INDEX IF NOT EXISTS idx_riders_presence
  ON public.riders(is_available,last_seen_at);

CREATE OR REPLACE FUNCTION qamvio_private.rider_set_availability(
  p_is_available boolean
)
RETURNS boolean
LANGUAGE plpgsql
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
  WHERE user_id=auth.uid()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider profile not found';
  END IF;

  IF p_is_available AND EXISTS (
    SELECT 1 FROM public.deliveries d
    WHERE d.rider_id=auth.uid()
      AND d.status IN ('assigned','picked_up')
  ) THEN
    RAISE EXCEPTION 'Complete your active delivery before going online';
  END IF;

  UPDATE public.riders
  SET is_available=p_is_available,
      last_seen_at=now()
  WHERE user_id=auth.uid();

  RETURN p_is_available;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_set_availability(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_set_availability(boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_set_availability(
  p_is_available boolean
)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_set_availability(p_is_available);
$$;
REVOKE ALL ON FUNCTION public.qm_rider_set_availability(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_set_availability(boolean) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_heartbeat()
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_updated boolean := false;
BEGIN
  IF auth.uid() IS NULL
     OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;

  UPDATE public.riders r
  SET last_seen_at=now()
  WHERE r.user_id=auth.uid()
    AND (
      r.is_available
      OR EXISTS (
        SELECT 1 FROM public.deliveries d
        WHERE d.rider_id=r.user_id
          AND d.status IN ('assigned','picked_up')
      )
    )
  RETURNING true INTO v_updated;

  RETURN coalesce(v_updated,false);
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_heartbeat() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_heartbeat() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_heartbeat()
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_heartbeat();
$$;
REVOKE ALL ON FUNCTION public.qm_rider_heartbeat() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_heartbeat() TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_get_presence()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL
     OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;

  SELECT jsonb_build_object(
    'is_available',r.is_available,
    'has_active_delivery',EXISTS (
      SELECT 1 FROM public.deliveries d
      WHERE d.rider_id=r.user_id
        AND d.status IN ('assigned','picked_up')
    ),
    'last_seen_at',r.last_seen_at
  )
  INTO v_result
  FROM public.riders r
  WHERE r.user_id=auth.uid();

  IF v_result IS NULL THEN
    RAISE EXCEPTION 'Rider profile not found';
  END IF;

  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_get_presence() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_get_presence() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_get_presence()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_get_presence();
$$;
REVOKE ALL ON FUNCTION public.qm_rider_get_presence() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_get_presence() TO authenticated;

-- Stop sending offers to riders whose app has stopped heartbeating.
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
  WHERE user_id=auth.uid();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider profile not found';
  END IF;

  IF NOT v_rider.is_available
     OR v_rider.last_seen_at IS NULL
     OR v_rider.last_seen_at < now()-interval '90 seconds'
     OR EXISTS (
       SELECT 1 FROM public.deliveries d
       WHERE d.rider_id=auth.uid()
         AND d.status IN ('assigned','picked_up')
     ) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT o.id,o.order_no,o.delivery_district,o.delivery_fee
  FROM public.deliveries d
  JOIN public.orders o ON o.id=d.order_id
  WHERE d.rider_id IS NULL
    AND d.status='assigned'
    AND o.status = 'ready'
    AND o.delivery_zone_id=v_rider.zone_id
  ORDER BY o.placed_at ASC;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_available_jobs() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_available_jobs() TO authenticated;

-- A stale rider cannot claim an order even if the old availability flag is true.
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

  SELECT * INTO v_rider
  FROM public.riders
  WHERE user_id=auth.uid()
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider profile not found';
  END IF;
  IF NOT v_rider.is_available
     OR v_rider.last_seen_at IS NULL
     OR v_rider.last_seen_at < now()-interval '90 seconds' THEN
    RAISE EXCEPTION 'Rider must be online with a recent heartbeat to accept a delivery';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.deliveries
    WHERE rider_id=auth.uid()
      AND status IN ('assigned','picked_up')
  ) THEN
    RAISE EXCEPTION 'Complete or reassign your active delivery before accepting another';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id=p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.status<>'ready' THEN
    RAISE EXCEPTION 'Only ready orders can be claimed';
  END IF;
  IF v_order.delivery_zone_id <> v_rider.zone_id THEN
    RAISE EXCEPTION 'Order is outside your assigned delivery zone';
  END IF;

  SELECT * INTO v_delivery
  FROM public.deliveries
  WHERE order_id=p_order_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_delivery.status<>'assigned'
     OR v_delivery.rider_id IS NOT NULL THEN
    RAISE EXCEPTION 'This delivery has already been claimed or is unavailable';
  END IF;

  UPDATE public.deliveries
  SET rider_id=auth.uid(),
      status='assigned',
      cod_to_collect=v_order.total,
      cod_collected=0,
      settlement_id=NULL,
      picked_up_at=NULL,
      delivered_at=NULL,
      proof_photo_url=NULL
  WHERE id=v_delivery.id;

  UPDATE public.riders
  SET is_available = false,
      last_seen_at=now()
  WHERE user_id=auth.uid();

  INSERT INTO public.notifications(user_id,title,body)
  VALUES
    (auth.uid(),'Delivery accepted','You accepted order '||v_order.order_no||'.'),
    (v_order.buyer_id,'Rider assigned','A rider has accepted your order '||v_order.order_no||'.');

  RETURN v_delivery.id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_claim_job(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_claim_job(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_rider_presence()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;

  WITH rider_rows AS (
    SELECT
      r.user_id,
      u.full_name,
      u.phone,
      r.vehicle_type,
      r.vehicle_no,
      z.name AS zone_name,
      r.is_available,
      r.last_seen_at,
      EXISTS (
        SELECT 1 FROM public.deliveries d
        WHERE d.rider_id=r.user_id
          AND d.status IN ('assigned','picked_up')
      ) AS has_active_delivery,
      (
        SELECT o.order_no
        FROM public.deliveries d
        JOIN public.orders o ON o.id=d.order_id
        WHERE d.rider_id=r.user_id
          AND d.status IN ('assigned','picked_up')
        ORDER BY d.created_at DESC
        LIMIT 1
      ) AS active_order_no
    FROM public.riders r
    JOIN public.users u ON u.id=r.user_id
    JOIN public.user_roles ur ON ur.user_id=r.user_id AND ur.role='rider'
    LEFT JOIN public.delivery_zones z ON z.id=r.zone_id
    WHERE u.is_active
  ),
  statuses AS (
    SELECT *,
      CASE
        WHEN has_active_delivery THEN 'busy'
        WHEN is_available
          AND last_seen_at IS NOT NULL
          AND last_seen_at >= now()-interval '90 seconds' THEN 'online'
        ELSE 'offline'
      END AS presence_status
    FROM rider_rows
  )
  SELECT jsonb_build_object(
    'total',count(*),
    'online',count(*) FILTER (WHERE presence_status='online'),
    'busy',count(*) FILTER (WHERE presence_status='busy'),
    'offline',count(*) FILTER (WHERE presence_status='offline'),
    'riders',coalesce(
      jsonb_agg(
        jsonb_build_object(
          'rider_id',user_id,
          'name',full_name,
          'phone',phone,
          'vehicle_type',vehicle_type,
          'vehicle_no',vehicle_no,
          'zone',zone_name,
          'status',presence_status,
          'last_seen_at',last_seen_at,
          'active_order_no',active_order_no
        )
        ORDER BY
          CASE presence_status WHEN 'online' THEN 0 WHEN 'busy' THEN 1 ELSE 2 END,
          full_name
      ),
      '[]'::jsonb
    )
  )
  INTO v_result
  FROM statuses;

  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_rider_presence() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_rider_presence() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_rider_presence()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_rider_presence();
$$;
REVOKE ALL ON FUNCTION public.qm_admin_rider_presence() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_rider_presence() TO authenticated;

NOTIFY pgrst, 'reload schema';
