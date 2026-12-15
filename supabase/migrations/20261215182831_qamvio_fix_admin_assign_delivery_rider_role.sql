
CREATE OR REPLACE FUNCTION qamvio_private.admin_assign_delivery(
  p_order_id uuid,
  p_rider_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_rider public.riders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_old_rider uuid;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.status <> 'ready' THEN
    RAISE EXCEPTION 'Only ready orders can be assigned to a rider';
  END IF;

  SELECT * INTO v_rider
  FROM public.riders
  WHERE user_id = p_rider_id
    AND is_available
  FOR UPDATE;

  IF NOT FOUND OR NOT EXISTS (
    SELECT 1
    FROM public.users u
    JOIN public.user_roles ur ON ur.user_id = u.id
    WHERE u.id = p_rider_id
      AND u.is_active
      AND ur.role = 'rider'
  ) THEN
    RAISE EXCEPTION 'Rider is unavailable or inactive';
  END IF;

  IF v_rider.zone_id <> v_order.delivery_zone_id THEN
    RAISE EXCEPTION 'Rider is not assigned to the order delivery zone';
  END IF;

  SELECT * INTO v_delivery
  FROM public.deliveries
  WHERE order_id = p_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery record not found';
  END IF;

  IF v_delivery.status IN ('picked_up', 'delivered') THEN
    RAISE EXCEPTION 'Delivery is already in progress or completed';
  END IF;

  v_old_rider := v_delivery.rider_id;

  UPDATE public.deliveries
  SET rider_id = p_rider_id,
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
  WHERE user_id = p_rider_id;

  IF v_old_rider IS NOT NULL AND v_old_rider <> p_rider_id THEN
    UPDATE public.riders
    SET is_available = true
    WHERE user_id = v_old_rider
      AND NOT EXISTS (
        SELECT 1
        FROM public.deliveries d
        WHERE d.rider_id = v_old_rider
          AND d.id <> v_delivery.id
          AND d.status IN ('assigned', 'picked_up')
      );
  END IF;

  INSERT INTO public.notifications(user_id, title, body)
  VALUES (
    p_rider_id,
    'New delivery assigned',
    'Order ' || v_order.order_no || ' has been assigned to you.'
  );

  PERFORM qamvio_private.write_admin_audit(
    'delivery_assigned',
    'deliveries',
    v_delivery.id,
    to_jsonb(v_delivery),
    jsonb_build_object(
      'delivery_id', v_delivery.id,
      'order_id', p_order_id,
      'rider_id', p_rider_id,
      'status', 'assigned'
    )
  );

  RETURN v_delivery.id;
END;
$function$;
