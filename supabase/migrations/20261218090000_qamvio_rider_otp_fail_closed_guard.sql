-- Fail closed: disable legacy Rider delivery completion until OTP verification
-- is implemented by the dedicated qm_rider_complete_delivery RPC.
-- This migration intentionally preserves pickup and failed-delivery transitions.
CREATE OR REPLACE FUNCTION qamvio_private.rider_update_delivery(
  p_delivery_id uuid,
  p_new_status text,
  p_cod_collected bigint DEFAULT NULL,
  p_proof_path text DEFAULT NULL,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery public.deliveries%ROWTYPE;
  v_order public.orders%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL
     OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;

  SELECT * INTO v_delivery
  FROM public.deliveries
  WHERE id = p_delivery_id
  FOR UPDATE;

  IF NOT FOUND OR v_delivery.rider_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Delivery is not assigned to this rider';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = v_delivery.order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery order not found';
  END IF;

  IF p_new_status = 'delivered' THEN
    RAISE EXCEPTION 'OTP verification is required; use qm_rider_complete_delivery';
  ELSIF p_new_status = 'picked_up' THEN
    IF v_delivery.status <> 'assigned' OR v_order.status <> 'ready' THEN
      RAISE EXCEPTION 'Only assigned ready deliveries can be picked up';
    END IF;

    UPDATE public.deliveries
    SET status = 'picked_up', picked_up_at = now()
    WHERE id = p_delivery_id;

    UPDATE public.orders SET status = 'out_for_delivery'
    WHERE id = v_order.id;

    INSERT INTO public.order_status_history(order_id,status,changed_by,note)
    VALUES (
      v_order.id, 'out_for_delivery', auth.uid(),
      coalesce(nullif(btrim(p_note),''), 'Rider picked up the order')
    );

    INSERT INTO public.notifications(user_id,title,body)
    VALUES (
      v_order.buyer_id, 'Order is on the way',
      'Your order ' || v_order.order_no || ' is out for delivery.'
    );

    RETURN 'picked_up';
  ELSIF p_new_status = 'failed' THEN
    IF v_delivery.status NOT IN ('assigned','picked_up') THEN
      RAISE EXCEPTION 'Only active deliveries can be marked failed';
    END IF;

    UPDATE public.deliveries SET status = 'failed'
    WHERE id = p_delivery_id;

    IF v_order.status = 'out_for_delivery' THEN
      UPDATE public.orders SET status = 'ready' WHERE id = v_order.id;
      INSERT INTO public.order_status_history(order_id,status,changed_by,note)
      VALUES (
        v_order.id, 'ready', auth.uid(),
        coalesce(nullif(btrim(p_note),''), 'Delivery attempt failed; order returned for reassignment')
      );
    END IF;

    UPDATE public.riders SET is_available = true
    WHERE user_id = auth.uid();

    RETURN 'failed';
  ELSE
    RAISE EXCEPTION 'Unsupported delivery status';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION qamvio_private.rider_update_delivery(uuid,text,bigint,text,text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_update_delivery(uuid,text,bigint,text,text)
  TO authenticated;

-- Keep the existing public SECURITY INVOKER wrapper; it delegates to the
-- private SECURITY DEFINER function whose execution is restricted above.
