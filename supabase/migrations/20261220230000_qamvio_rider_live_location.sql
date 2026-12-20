-- Live Rider GPS tracking for an active delivery.
--
-- Privacy by design:
--   * Only the LATEST point per delivery is stored (no location history).
--   * Only the assigned Rider can write, and only while the delivery is picked_up.
--   * Only the Buyer who owns the order can read it, and only while the order is
--     out_for_delivery. Sellers, other Riders and anon get nothing.
--   * The row is deleted automatically when the delivery stops being picked_up
--     (delivered, failed, reassigned).
--   * recorded_at is set by the server, never trusted from the client.
-- Clients have no direct table privileges; access is through SECURITY DEFINER
-- functions behind public SECURITY INVOKER wrappers (project pattern).

CREATE TABLE IF NOT EXISTS qamvio_private.rider_live_location (
  delivery_id uuid PRIMARY KEY REFERENCES public.deliveries(id) ON DELETE CASCADE,
  rider_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  lat double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lng double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
  accuracy_m real CHECK (accuracy_m IS NULL OR accuracy_m BETWEEN 0 AND 100000),
  speed_mps real CHECK (speed_mps IS NULL OR speed_mps BETWEEN 0 AND 100),
  heading_deg real CHECK (heading_deg IS NULL OR heading_deg BETWEEN 0 AND 360),
  recorded_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE qamvio_private.rider_live_location ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE qamvio_private.rider_live_location FROM PUBLIC, anon, authenticated;
-- No policies on purpose: only the SECURITY DEFINER functions below can access it.

-- Rider -> server. Returns a status text instead of raising for expected cases
-- so the app does not spam errors.
CREATE OR REPLACE FUNCTION qamvio_private.rider_report_location(
  p_delivery_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision DEFAULT NULL,
  p_speed_mps double precision DEFAULT NULL,
  p_heading_deg double precision DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_acc real;
  v_speed real;
  v_heading real;
  v_rows integer;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;
  -- Sanity bounds: Afghanistan only. Rejects garbage and obvious spoofing.
  IF p_lat IS NULL OR p_lng IS NULL
     OR p_lat NOT BETWEEN 29.0 AND 38.9
     OR p_lng NOT BETWEEN 60.0 AND 75.2 THEN
    RETURN 'out_of_range';
  END IF;

  SELECT * INTO v_d FROM public.deliveries WHERE id = p_delivery_id FOR UPDATE;
  IF NOT FOUND OR v_d.rider_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Delivery is not assigned to this rider';
  END IF;
  IF v_d.status <> 'picked_up' OR NOT EXISTS (
    SELECT 1 FROM public.orders WHERE id = v_d.order_id AND status = 'out_for_delivery'
  ) THEN
    RETURN 'not_active';
  END IF;

  v_acc := CASE WHEN p_accuracy_m BETWEEN 0 AND 100000 THEN p_accuracy_m END;
  v_speed := CASE WHEN p_speed_mps BETWEEN 0 AND 100 THEN p_speed_mps END;
  v_heading := CASE WHEN p_heading_deg BETWEEN 0 AND 360 THEN p_heading_deg END;

  INSERT INTO qamvio_private.rider_live_location AS l
    (delivery_id, rider_id, lat, lng, accuracy_m, speed_mps, heading_deg, recorded_at)
  VALUES
    (p_delivery_id, auth.uid(), p_lat, p_lng, v_acc, v_speed, v_heading, now())
  ON CONFLICT (delivery_id) DO UPDATE SET
    rider_id = EXCLUDED.rider_id,
    lat = EXCLUDED.lat,
    lng = EXCLUDED.lng,
    accuracy_m = EXCLUDED.accuracy_m,
    speed_mps = EXCLUDED.speed_mps,
    heading_deg = EXCLUDED.heading_deg,
    recorded_at = now()
  WHERE l.recorded_at <= now() - interval '3 seconds';   -- server-side rate limit

  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN CASE WHEN v_rows > 0 THEN 'ok' ELSE 'too_frequent' END;
END;
$$;

-- Buyer <- server. Never returns another buyer's rider.
CREATE OR REPLACE FUNCTION qamvio_private.buyer_get_rider_location(p_delivery_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_d public.deliveries%ROWTYPE;
  v_o public.orders%ROWTYPE;
  v_l qamvio_private.rider_live_location%ROWTYPE;
  v_age integer;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;
  SELECT * INTO v_d FROM public.deliveries WHERE id = p_delivery_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery not found'; END IF;
  SELECT * INTO v_o FROM public.orders WHERE id = v_d.order_id;
  IF v_o.buyer_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Delivery not found';
  END IF;
  IF v_d.status <> 'picked_up' OR v_o.status <> 'out_for_delivery' THEN
    RETURN jsonb_build_object('status', 'not_available');
  END IF;

  SELECT * INTO v_l FROM qamvio_private.rider_live_location WHERE delivery_id = p_delivery_id;
  IF NOT FOUND OR v_l.rider_id IS DISTINCT FROM v_d.rider_id THEN
    RETURN jsonb_build_object('status', 'waiting');
  END IF;

  v_age := greatest(extract(epoch FROM (now() - v_l.recorded_at))::integer, 0);
  IF v_age > 90 THEN
    RETURN jsonb_build_object('status', 'waiting');
  END IF;
  RETURN jsonb_build_object(
    'status', CASE WHEN v_age > 60 THEN 'stale' ELSE 'live' END,
    'lat', v_l.lat,
    'lng', v_l.lng,
    'accuracy_m', v_l.accuracy_m,
    'speed_mps', v_l.speed_mps,
    'heading_deg', v_l.heading_deg,
    'age_seconds', v_age
  );
END;
$$;

-- Remove the point as soon as the delivery is no longer actively being delivered.
CREATE OR REPLACE FUNCTION qamvio_private.rider_live_location_cleanup()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  DELETE FROM qamvio_private.rider_live_location WHERE delivery_id = NEW.id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_live_location_cleanup() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS deliveries_rider_live_location_cleanup ON public.deliveries;
CREATE TRIGGER deliveries_rider_live_location_cleanup
AFTER UPDATE OF status, rider_id ON public.deliveries
FOR EACH ROW
WHEN (NEW.status <> 'picked_up' OR OLD.rider_id IS DISTINCT FROM NEW.rider_id)
EXECUTE FUNCTION qamvio_private.rider_live_location_cleanup();

-- Grants + public SECURITY INVOKER wrappers
REVOKE ALL ON FUNCTION qamvio_private.rider_report_location(uuid,double precision,double precision,double precision,double precision,double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_report_location(uuid,double precision,double precision,double precision,double precision,double precision) TO authenticated;
REVOKE ALL ON FUNCTION qamvio_private.buyer_get_rider_location(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.buyer_get_rider_location(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_report_location(
  p_delivery_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision DEFAULT NULL,
  p_speed_mps double precision DEFAULT NULL,
  p_heading_deg double precision DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_report_location(
    p_delivery_id, p_lat, p_lng, p_accuracy_m, p_speed_mps, p_heading_deg);
$$;
REVOKE ALL ON FUNCTION public.qm_rider_report_location(uuid,double precision,double precision,double precision,double precision,double precision) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_report_location(uuid,double precision,double precision,double precision,double precision,double precision) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_buyer_get_rider_location(p_delivery_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$ SELECT qamvio_private.buyer_get_rider_location(p_delivery_id); $$;
REVOKE ALL ON FUNCTION public.qm_buyer_get_rider_location(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_buyer_get_rider_location(uuid) TO authenticated;
