
-- QAMVIO MARKET STEP 4B: transactional ordering, delivery and finance RPCs.

CREATE OR REPLACE FUNCTION qamvio_private.place_order(
  p_shop_id uuid,
  p_address_id uuid,
  p_items jsonb,
  p_note text DEFAULT NULL
)
RETURNS TABLE(order_id uuid, order_no text, subtotal bigint, delivery_fee bigint, total bigint, status text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_address public.addresses%ROWTYPE;
  v_zone public.delivery_zones%ROWTYPE;
  v_shop public.shops%ROWTYPE;
  v_item record;
  v_product public.products%ROWTYPE;
  v_count integer;
  v_subtotal numeric := 0;
  v_total_weight numeric := 0;
  v_line_total bigint;
  v_delivery_fee bigint;
  v_commission_pct numeric;
  v_commission_amount bigint;
  v_order_id uuid;
  v_order_no text;
  v_items_snapshot jsonb := '[]'::jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;

  IF p_shop_id IS NULL OR p_address_id IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) < 1 OR jsonb_array_length(p_items) > 50 THEN
    RAISE EXCEPTION 'A shop, delivery address and 1 to 50 cart items are required';
  END IF;

  SELECT * INTO v_address
  FROM public.addresses
  WHERE id=p_address_id AND user_id=auth.uid()
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery address not found for this buyer';
  END IF;

  SELECT * INTO v_zone
  FROM public.delivery_zones
  WHERE id=v_address.zone_id AND is_active
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery zone is inactive or unavailable';
  END IF;

  SELECT * INTO v_shop
  FROM public.shops
  WHERE id=p_shop_id AND status='approved'
  FOR SHARE;
  IF NOT FOUND OR NOT qamvio_private.public_shop(p_shop_id) THEN
    RAISE EXCEPTION 'Shop is not available for ordering';
  END IF;

  SELECT count(*) INTO v_count
  FROM jsonb_to_recordset(p_items) AS x(product_id uuid, qty numeric);
  IF v_count <> jsonb_array_length(p_items) THEN
    RAISE EXCEPTION 'Every cart item must include product_id and qty';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid, qty numeric)
    GROUP BY product_id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Duplicate products in one cart are not allowed; combine quantities';
  END IF;

  -- Lock product rows in a deterministic order to prevent overselling and reduce deadlocks.
  FOR v_item IN
    SELECT x.product_id,x.qty
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid, qty numeric)
    ORDER BY x.product_id
  LOOP
    IF v_item.product_id IS NULL OR v_item.qty IS NULL OR v_item.qty='NaN'::numeric
       OR v_item.qty<=0 OR v_item.qty>1000000 OR v_item.qty<>round(v_item.qty,3) THEN
      RAISE EXCEPTION 'Invalid product or quantity in cart';
    END IF;

    SELECT * INTO v_product
    FROM public.products
    WHERE id=v_item.product_id
      AND shop_id=p_shop_id
      AND is_listed
      AND deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'A cart product is unavailable or belongs to another shop';
    END IF;
    IF v_product.stock_qty < v_item.qty THEN
      RAISE EXCEPTION 'Insufficient stock for product: %',v_product.name;
    END IF;
    IF v_product.unit IN ('piece','carton') AND v_item.qty<>trunc(v_item.qty) THEN
      RAISE EXCEPTION 'Piece and carton quantities must be whole numbers';
    END IF;

    v_line_total := round(v_product.price * v_item.qty)::bigint;
    v_subtotal := v_subtotal + v_line_total;
    v_total_weight := v_total_weight + (v_product.weight_kg * v_item.qty);

    v_items_snapshot := v_items_snapshot || jsonb_build_array(jsonb_build_object(
      'product_id',v_product.id,
      'product_name',v_product.name,
      'unit',v_product.unit,
      'unit_price',v_product.price,
      'qty',v_item.qty,
      'weight_kg',v_product.weight_kg,
      'line_total',v_line_total
    ));
  END LOOP;

  IF v_subtotal < v_zone.min_order THEN
    RAISE EXCEPTION 'Order is below the minimum amount for this delivery zone';
  END IF;

  IF v_zone.free_above IS NOT NULL AND v_subtotal >= v_zone.free_above THEN
    v_delivery_fee := 0;
  ELSE
    v_delivery_fee := v_zone.base_fee + (v_zone.per_kg_fee * ceil(v_total_weight))::bigint;
  END IF;

  v_commission_pct := v_shop.commission_pct;
  v_commission_amount := round(v_subtotal * v_commission_pct / 100)::bigint;

  INSERT INTO public.orders(
    buyer_id,shop_id,address_id,delivery_zone_id,
    delivery_address_label,delivery_province,delivery_district,delivery_street,
    delivery_lat,delivery_lng,status,delivery_method,
    subtotal,delivery_fee,discount,total,commission_pct,commission_amount,
    payment_method,payment_status,note
  )
  VALUES (
    auth.uid(),p_shop_id,p_address_id,v_zone.id,
    v_address.label,v_address.province,v_address.district,v_address.street,
    v_address.lat,v_address.lng,'placed','platform',
    v_subtotal::bigint,v_delivery_fee,0,(v_subtotal+v_delivery_fee)::bigint,
    v_commission_pct,v_commission_amount,'cod','unpaid',nullif(btrim(p_note),'')
  )
  RETURNING id,orders.order_no INTO v_order_id,v_order_no;

  PERFORM set_config('app.movement_type','sale',true);
  PERFORM set_config('app.order_id',v_order_id::text,true);
  PERFORM set_config('app.movement_note','Stock reserved for order '||v_order_no,true);

  FOR v_item IN SELECT value FROM jsonb_array_elements(v_items_snapshot)
  LOOP
    INSERT INTO public.order_items(
      order_id,product_id,product_name,unit,unit_price,qty,weight_kg,line_total
    )
    VALUES (
      v_order_id,
      (v_item.value->>'product_id')::uuid,
      v_item.value->>'product_name',
      v_item.value->>'unit',
      (v_item.value->>'unit_price')::bigint,
      (v_item.value->>'qty')::numeric,
      (v_item.value->>'weight_kg')::numeric,
      (v_item.value->>'line_total')::bigint
    );

    UPDATE public.products
    SET stock_qty=stock_qty-(v_item.value->>'qty')::numeric
    WHERE id=(v_item.value->>'product_id')::uuid;
  END LOOP;

  INSERT INTO public.payments(order_id,method,amount,status)
  VALUES (v_order_id,'cod',(v_subtotal+v_delivery_fee)::bigint,'pending');

  INSERT INTO public.deliveries(order_id,cod_to_collect,status)
  VALUES (v_order_id,(v_subtotal+v_delivery_fee)::bigint,'assigned');

  INSERT INTO public.order_status_history(order_id,status,changed_by,note)
  VALUES (v_order_id,'placed',auth.uid(),'Order placed by buyer');

  INSERT INTO public.notifications(user_id,title,body)
  VALUES (
    v_shop.owner_id,
    'New order received',
    'A new order '||v_order_no||' has been placed.'
  );

  RETURN QUERY
  SELECT v_order_id,v_order_no,v_subtotal::bigint,v_delivery_fee,
         (v_subtotal+v_delivery_fee)::bigint,'placed'::text;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.place_order(uuid,uuid,jsonb,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.place_order(uuid,uuid,jsonb,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_place_order(
  p_shop_id uuid,
  p_address_id uuid,
  p_items jsonb,
  p_note text DEFAULT NULL
)
RETURNS TABLE(order_id uuid, order_no text, subtotal bigint, delivery_fee bigint, total bigint, status text)
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.place_order(p_shop_id,p_address_id,p_items,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_place_order(uuid,uuid,jsonb,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_place_order(uuid,uuid,jsonb,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.buyer_cancel_order(
  p_order_id uuid,
  p_reason text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_shop_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;
  IF nullif(btrim(p_reason),'') IS NULL THEN
    RAISE EXCEPTION 'A cancellation reason is required';
  END IF;

  SELECT * INTO v_order FROM public.orders
  WHERE id=p_order_id AND buyer_id=auth.uid()
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Order not found'; END IF;
  IF v_order.status NOT IN ('placed','accepted') THEN
    RAISE EXCEPTION 'This order can no longer be cancelled by the buyer';
  END IF;

  PERFORM set_config('app.movement_type','cancel_restock',true);
  PERFORM set_config('app.order_id',v_order.id::text,true);
  PERFORM set_config('app.movement_note','Stock returned after buyer cancellation',true);

  UPDATE public.products p
  SET stock_qty=p.stock_qty+oi.qty
  FROM public.order_items oi
  WHERE oi.order_id=v_order.id AND oi.product_id=p.id;

  UPDATE public.orders
  SET status='cancelled',cancel_reason=btrim(p_reason),cancelled_by=auth.uid()
  WHERE id=v_order.id;

  SELECT * INTO v_delivery FROM public.deliveries WHERE order_id=v_order.id FOR UPDATE;
  IF FOUND AND v_delivery.rider_id IS NOT NULL AND v_delivery.status IN ('assigned','picked_up') THEN
    UPDATE public.riders SET is_available=true WHERE user_id=v_delivery.rider_id
      AND NOT EXISTS (
        SELECT 1 FROM public.deliveries d
        WHERE d.rider_id=v_delivery.rider_id AND d.id<>v_delivery.id AND d.status IN ('assigned','picked_up')
      );
  END IF;
  UPDATE public.deliveries SET status='failed' WHERE order_id=v_order.id AND status IN ('assigned','picked_up');
  UPDATE public.payments SET status='failed' WHERE order_id=v_order.id AND status='pending';

  INSERT INTO public.order_status_history(order_id,status,changed_by,note)
  VALUES (v_order.id,'cancelled',auth.uid(),btrim(p_reason));

  SELECT owner_id INTO v_shop_owner FROM public.shops WHERE id=v_order.shop_id;
  INSERT INTO public.notifications(user_id,title,body)
  VALUES (v_shop_owner,'Order cancelled','Order '||v_order.order_no||' was cancelled by the buyer.');

  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.buyer_cancel_order(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.buyer_cancel_order(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_buyer_cancel_order(p_order_id uuid,p_reason text)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.buyer_cancel_order(p_order_id,p_reason);
$$;
REVOKE ALL ON FUNCTION public.qm_buyer_cancel_order(uuid,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_buyer_cancel_order(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.seller_update_order_status(
  p_order_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_allowed boolean := false;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('seller') THEN
    RAISE EXCEPTION 'Active seller account required';
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Order not found'; END IF;
  IF NOT qamvio_private.owns_shop(v_order.shop_id) THEN
    RAISE EXCEPTION 'This order does not belong to your shop';
  END IF;

  v_allowed :=
    (v_order.status='placed' AND p_new_status='accepted') OR
    (v_order.status='accepted' AND p_new_status='preparing') OR
    (v_order.status='preparing' AND p_new_status='ready');
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'Invalid seller order status transition: % -> %',v_order.status,p_new_status;
  END IF;

  UPDATE public.orders SET status=p_new_status WHERE id=p_order_id;
  INSERT INTO public.order_status_history(order_id,status,changed_by,note)
  VALUES (p_order_id,p_new_status,auth.uid(),nullif(btrim(p_note),'Seller updated order'));

  INSERT INTO public.notifications(user_id,title,body)
  VALUES (
    v_order.buyer_id,
    'Order status updated',
    'Your order '||v_order.order_no||' is now '||replace(p_new_status,'_',' ')||'.'
  );

  RETURN p_new_status;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.seller_update_order_status(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.seller_update_order_status(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_seller_update_order_status(
  p_order_id uuid,
  p_new_status text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.seller_update_order_status(p_order_id,p_new_status,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_seller_update_order_status(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_seller_update_order_status(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_assign_delivery(
  p_order_id uuid,
  p_rider_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_rider public.riders%ROWTYPE;
  v_delivery public.deliveries%ROWTYPE;
  v_old_rider uuid;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;

  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.status<>'ready' THEN
    RAISE EXCEPTION 'Only ready orders can be assigned to a rider';
  END IF;

  SELECT * INTO v_rider FROM public.riders
  WHERE user_id=p_rider_id AND is_available
  FOR UPDATE;
  IF NOT FOUND OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Rider is unavailable or inactive';
  END IF;
  IF v_rider.zone_id<>v_order.delivery_zone_id THEN
    RAISE EXCEPTION 'Rider is not assigned to the order delivery zone';
  END IF;

  SELECT * INTO v_delivery FROM public.deliveries WHERE order_id=p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery record not found'; END IF;
  IF v_delivery.status IN ('picked_up','delivered') THEN
    RAISE EXCEPTION 'Delivery is already in progress or completed';
  END IF;
  v_old_rider := v_delivery.rider_id;

  UPDATE public.deliveries
  SET rider_id=p_rider_id,status='assigned',cod_to_collect=v_order.total,
      cod_collected=0,settlement_id=NULL,picked_up_at=NULL,delivered_at=NULL,proof_photo_url=NULL
  WHERE id=v_delivery.id;

  UPDATE public.riders SET is_available=false WHERE user_id=p_rider_id;
  IF v_old_rider IS NOT NULL AND v_old_rider<>p_rider_id THEN
    UPDATE public.riders SET is_available=true WHERE user_id=v_old_rider
      AND NOT EXISTS (
        SELECT 1 FROM public.deliveries d
        WHERE d.rider_id=v_old_rider AND d.id<>v_delivery.id AND d.status IN ('assigned','picked_up')
      );
  END IF;

  INSERT INTO public.notifications(user_id,title,body)
  VALUES (p_rider_id,'New delivery assigned','Order '||v_order.order_no||' has been assigned to you.');

  PERFORM qamvio_private.write_admin_audit(
    'delivery_assigned','deliveries',v_delivery.id,
    to_jsonb(v_delivery),
    jsonb_build_object('delivery_id',v_delivery.id,'order_id',p_order_id,'rider_id',p_rider_id,'status','assigned')
  );

  RETURN v_delivery.id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_assign_delivery(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_assign_delivery(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_assign_delivery(p_order_id uuid,p_rider_id uuid)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_assign_delivery(p_order_id,p_rider_id);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_assign_delivery(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_assign_delivery(uuid,uuid) TO authenticated;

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
  v_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;

  SELECT * INTO v_delivery FROM public.deliveries WHERE id=p_delivery_id FOR UPDATE;
  IF NOT FOUND OR v_delivery.rider_id<>auth.uid() THEN
    RAISE EXCEPTION 'Delivery is not assigned to this rider';
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id=v_delivery.order_id FOR UPDATE;

  IF p_new_status='picked_up' THEN
    IF v_delivery.status<>'assigned' OR v_order.status<>'ready' THEN
      RAISE EXCEPTION 'Only assigned ready deliveries can be picked up';
    END IF;
    UPDATE public.deliveries SET status='picked_up',picked_up_at=now() WHERE id=p_delivery_id;
    UPDATE public.orders SET status='out_for_delivery' WHERE id=v_order.id;
    INSERT INTO public.order_status_history(order_id,status,changed_by,note)
    VALUES (v_order.id,'out_for_delivery',auth.uid(),coalesce(nullif(btrim(p_note),''),'Rider picked up the order'));
    INSERT INTO public.notifications(user_id,title,body)
    VALUES (v_order.buyer_id,'Order is on the way','Your order '||v_order.order_no||' is out for delivery.');
    RETURN 'picked_up';
  ELSIF p_new_status='delivered' THEN
    IF v_delivery.status<>'picked_up' OR v_order.status<>'out_for_delivery' THEN
      RAISE EXCEPTION 'Only picked-up deliveries can be completed';
    END IF;
    IF p_cod_collected IS NULL OR p_cod_collected<>v_delivery.cod_to_collect THEN
      RAISE EXCEPTION 'The full cash-on-delivery amount must be collected before completing delivery';
    END IF;
    IF p_proof_path IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM storage.objects
      WHERE bucket_id='delivery-proofs' AND name=p_proof_path
        AND owner_id=auth.uid()::text
    ) THEN
      RAISE EXCEPTION 'Delivery proof must be uploaded by this rider to the delivery-proofs bucket';
    END IF;

    UPDATE public.deliveries
    SET status='delivered',cod_collected=p_cod_collected,delivered_at=now(),
        proof_photo_url=p_proof_path
    WHERE id=p_delivery_id;

    UPDATE public.orders
    SET status='delivered',payment_status='paid',delivered_at=now()
    WHERE id=v_order.id;

    UPDATE public.payments
    SET status='collected',updated_at=now()
    WHERE order_id=v_order.id AND status='pending';

    IF EXISTS (
      SELECT 1 FROM public.wallet_transactions
      WHERE order_id=v_order.id AND type='sale'
    ) THEN
      RAISE EXCEPTION 'Sale ledger already exists for this order';
    END IF;

    INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description)
    VALUES (v_order.shop_id,v_order.id,'sale',v_order.subtotal,'Seller merchandise sale credit');

    IF v_order.commission_amount>0 THEN
      INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description)
      VALUES (v_order.shop_id,v_order.id,'commission',-v_order.commission_amount,'Platform commission');
    END IF;

    INSERT INTO public.order_status_history(order_id,status,changed_by,note)
    VALUES (v_order.id,'delivered',auth.uid(),coalesce(nullif(btrim(p_note),''),'COD collected and delivery completed'));

    UPDATE public.riders SET is_available=true WHERE user_id=auth.uid();
    SELECT owner_id INTO v_owner FROM public.shops WHERE id=v_order.shop_id;

    INSERT INTO public.notifications(user_id,title,body)
    VALUES
      (v_order.buyer_id,'Order delivered','Your order '||v_order.order_no||' has been delivered.'),
      (v_owner,'Order completed','Order '||v_order.order_no||' has been delivered and credited to your wallet.');

    RETURN 'delivered';
  ELSIF p_new_status='failed' THEN
    IF v_delivery.status NOT IN ('assigned','picked_up') THEN
      RAISE EXCEPTION 'Only active deliveries can be marked failed';
    END IF;

    UPDATE public.deliveries SET status='failed' WHERE id=p_delivery_id;
    IF v_order.status='out_for_delivery' THEN
      UPDATE public.orders SET status='ready' WHERE id=v_order.id;
      INSERT INTO public.order_status_history(order_id,status,changed_by,note)
      VALUES (v_order.id,'ready',auth.uid(),coalesce(nullif(btrim(p_note),''),'Delivery attempt failed; order returned for reassignment'));
    END IF;
    UPDATE public.riders SET is_available=true WHERE user_id=auth.uid();
    RETURN 'failed';
  ELSE
    RAISE EXCEPTION 'Unsupported delivery status';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_update_delivery(uuid,text,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_update_delivery(uuid,text,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_update_delivery(
  p_delivery_id uuid,
  p_new_status text,
  p_cod_collected bigint DEFAULT NULL,
  p_proof_path text DEFAULT NULL,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_update_delivery(p_delivery_id,p_new_status,p_cod_collected,p_proof_path,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_rider_update_delivery(uuid,text,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_update_delivery(uuid,text,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_order_details_v2()
RETURNS TABLE(
  delivery_id uuid,
  order_id uuid,
  order_no text,
  buyer_name text,
  buyer_phone text,
  province text,
  district text,
  street text,
  lat numeric,
  lng numeric,
  cod_to_collect bigint,
  delivery_status text,
  items jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR (NOT qamvio_private.is_admin() AND NOT qamvio_private.has_role('rider')) THEN
    RAISE EXCEPTION 'Active rider or administrator account required';
  END IF;

  RETURN QUERY
  SELECT
    d.id,o.id,o.order_no,u.full_name,u.phone,
    o.delivery_province,o.delivery_district,o.delivery_street,
    o.delivery_lat,o.delivery_lng,d.cod_to_collect,d.status,
    coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'product_name',oi.product_name,
        'unit',oi.unit,
        'qty',oi.qty,
        'unit_price',oi.unit_price,
        'line_total',oi.line_total
      ) ORDER BY oi.created_at)
      FROM public.order_items oi WHERE oi.order_id=o.id
    ),'[]'::jsonb)
  FROM public.deliveries d
  JOIN public.orders o ON o.id=d.order_id
  JOIN public.users u ON u.id=o.buyer_id
  WHERE d.status IN ('assigned','picked_up')
    AND o.status NOT IN ('cancelled','refunded','delivered')
    AND (
      qamvio_private.is_admin()
      OR (d.rider_id=auth.uid() AND qamvio_private.has_role('rider'))
    );
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_order_details_v2() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_order_details_v2() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_order_details_v2()
RETURNS TABLE(
  delivery_id uuid,
  order_id uuid,
  order_no text,
  buyer_name text,
  buyer_phone text,
  province text,
  district text,
  street text,
  lat numeric,
  lng numeric,
  cod_to_collect bigint,
  delivery_status text,
  items jsonb
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.rider_order_details_v2();
$$;
REVOKE ALL ON FUNCTION public.qm_rider_order_details_v2() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_order_details_v2() TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.buyer_request_refund(
  p_order_id uuid,
  p_amount bigint,
  p_reason text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_reserved bigint;
  v_refund_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;
  IF p_amount IS NULL OR p_amount<=0 OR nullif(btrim(p_reason),'') IS NULL THEN
    RAISE EXCEPTION 'A positive refund amount and reason are required';
  END IF;

  SELECT * INTO v_order FROM public.orders
  WHERE id=p_order_id AND buyer_id=auth.uid()
  FOR UPDATE;
  IF NOT FOUND OR v_order.status<>'delivered' OR v_order.payment_status<>'paid' THEN
    RAISE EXCEPTION 'Only delivered and paid orders can be refunded';
  END IF;

  SELECT coalesce(sum(amount),0)::bigint INTO v_reserved
  FROM public.refunds
  WHERE order_id=p_order_id AND status IN ('requested','approved','processed');

  IF p_amount > v_order.subtotal-v_reserved THEN
    RAISE EXCEPTION 'Refund exceeds the remaining refundable merchandise amount';
  END IF;

  INSERT INTO public.refunds(order_id,amount,reason,requested_by,status)
  VALUES (p_order_id,p_amount,btrim(p_reason),auth.uid(),'requested')
  RETURNING id INTO v_refund_id;

  INSERT INTO public.notifications(user_id,title,body)
  SELECT s.owner_id,'Refund requested','A buyer requested a refund for order '||v_order.order_no||'.'
  FROM public.shops s WHERE s.id=v_order.shop_id;

  RETURN v_refund_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.buyer_request_refund(uuid,bigint,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.buyer_request_refund(uuid,bigint,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_buyer_request_refund(p_order_id uuid,p_amount bigint,p_reason text)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.buyer_request_refund(p_order_id,p_amount,p_reason);
$$;
REVOKE ALL ON FUNCTION public.qm_buyer_request_refund(uuid,bigint,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_buyer_request_refund(uuid,bigint,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_process_refund(
  p_refund_id uuid,
  p_action text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_refund public.refunds%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_balance bigint;
  v_refunded bigint;
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_action NOT IN ('approve','reject','process') THEN RAISE EXCEPTION 'Action must be approve, reject or process'; END IF;

  SELECT * INTO v_refund FROM public.refunds WHERE id=p_refund_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Refund request not found'; END IF;
  SELECT * INTO v_order FROM public.orders WHERE id=v_refund.order_id FOR UPDATE;
  PERFORM 1 FROM public.shops WHERE id=v_order.shop_id FOR UPDATE;
  v_old := to_jsonb(v_refund);

  IF p_action='approve' THEN
    IF v_refund.status<>'requested' THEN RAISE EXCEPTION 'Only requested refunds can be approved'; END IF;
    UPDATE public.refunds SET status='approved',processed_by=auth.uid(),note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  ELSIF p_action='reject' THEN
    IF v_refund.status NOT IN ('requested','approved') THEN RAISE EXCEPTION 'This refund can no longer be rejected'; END IF;
    UPDATE public.refunds SET status='rejected',processed_by=auth.uid(),processed_at=now(),note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  ELSE
    IF v_refund.status<>'approved' THEN RAISE EXCEPTION 'Only approved refunds can be processed'; END IF;

    SELECT coalesce(balance,0) INTO v_balance
    FROM public.shop_wallet_balances WHERE shop_id=v_order.shop_id;
    v_balance := coalesce(v_balance,0);
    IF v_balance < v_refund.amount THEN
      RAISE EXCEPTION 'Shop wallet does not have enough available balance for this refund';
    END IF;

    SELECT coalesce(sum(amount),0)::bigint INTO v_refunded
    FROM public.refunds
    WHERE order_id=v_order.id AND status='processed';
    IF v_refunded + v_refund.amount > v_order.subtotal THEN
      RAISE EXCEPTION 'Processed refunds would exceed the order merchandise subtotal';
    END IF;

    INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description,refund_id)
    VALUES (v_order.shop_id,v_order.id,'refund',-v_refund.amount,
            'Buyer refund processed',v_refund.id);

    UPDATE public.refunds
    SET status='processed',processed_by=auth.uid(),processed_at=now(),
        note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  END IF;

  SELECT to_jsonb(r) INTO v_new FROM public.refunds r WHERE id=p_refund_id;
  PERFORM qamvio_private.write_admin_audit(
    'refund_'||p_action,'refunds',p_refund_id,v_old,v_new
  );

  IF p_action='process' THEN
    SELECT coalesce(sum(amount),0)::bigint INTO v_refunded
    FROM public.refunds WHERE order_id=v_order.id AND status='processed';
    IF v_refunded>=v_order.subtotal THEN
      UPDATE public.orders SET status='refunded',payment_status='refunded' WHERE id=v_order.id;
      UPDATE public.payments SET status='refunded',updated_at=now() WHERE order_id=v_order.id;
      INSERT INTO public.order_status_history(order_id,status,changed_by,note)
      VALUES (v_order.id,'refunded',auth.uid(),'Merchandise subtotal fully refunded');
    END IF;
  END IF;

  RETURN CASE WHEN p_action='process' THEN 'processed' ELSE p_action||'d' END;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_process_refund(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_process_refund(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_process_refund(
  p_refund_id uuid,
  p_action text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_process_refund(p_refund_id,p_action,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_process_refund(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_process_refund(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.seller_request_payout(
  p_shop_id uuid,
  p_amount bigint,
  p_method text,
  p_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_balance bigint;
  v_reserved bigint;
  v_payout_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR NOT qamvio_private.owns_shop(p_shop_id) THEN
    RAISE EXCEPTION 'Active owner of this shop required';
  END IF;
  IF p_amount IS NULL OR p_amount<=0 OR nullif(btrim(p_method),'') IS NULL THEN
    RAISE EXCEPTION 'Positive payout amount and payment method are required';
  END IF;

  PERFORM 1 FROM public.shops WHERE id=p_shop_id AND status='approved' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Only approved shops can request payouts'; END IF;

  SELECT coalesce(balance,0) INTO v_balance
  FROM public.shop_wallet_balances WHERE shop_id=p_shop_id;
  v_balance := coalesce(v_balance,0);

  SELECT coalesce(sum(amount),0)::bigint INTO v_reserved
  FROM public.payouts WHERE shop_id=p_shop_id AND status='requested';

  IF p_amount > v_balance-v_reserved THEN
    RAISE EXCEPTION 'Requested payout exceeds available wallet balance';
  END IF;

  INSERT INTO public.payouts(shop_id,amount,method,status,note)
  VALUES (p_shop_id,p_amount,btrim(p_method),'requested',nullif(btrim(p_note),''))
  RETURNING id INTO v_payout_id;

  RETURN v_payout_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.seller_request_payout(uuid,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.seller_request_payout(uuid,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_seller_request_payout(
  p_shop_id uuid,
  p_amount bigint,
  p_method text,
  p_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.seller_request_payout(p_shop_id,p_amount,p_method,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_seller_request_payout(uuid,bigint,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_seller_request_payout(uuid,bigint,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_process_payout(
  p_payout_id uuid,
  p_action text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payout public.payouts%ROWTYPE;
  v_balance bigint;
  v_other_reserved bigint;
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_action NOT IN ('paid','rejected') THEN RAISE EXCEPTION 'Action must be paid or rejected'; END IF;

  SELECT * INTO v_payout FROM public.payouts WHERE id=p_payout_id FOR UPDATE;
  IF NOT FOUND OR v_payout.status<>'requested' THEN
    RAISE EXCEPTION 'Only requested payouts can be processed';
  END IF;
  PERFORM 1 FROM public.shops WHERE id=v_payout.shop_id FOR UPDATE;
  v_old := to_jsonb(v_payout);

  IF p_action='paid' THEN
    SELECT coalesce(balance,0) INTO v_balance
    FROM public.shop_wallet_balances WHERE shop_id=v_payout.shop_id;
    v_balance := coalesce(v_balance,0);

    SELECT coalesce(sum(amount),0)::bigint INTO v_other_reserved
    FROM public.payouts
    WHERE shop_id=v_payout.shop_id AND status='requested' AND id<>p_payout_id;

    IF v_balance < v_payout.amount+v_other_reserved THEN
      RAISE EXCEPTION 'Wallet balance is insufficient after reserving other pending payouts';
    END IF;

    INSERT INTO public.wallet_transactions(shop_id,type,amount,description,payout_id)
    VALUES (v_payout.shop_id,'payout',-v_payout.amount,'Seller payout paid',v_payout.id);

    UPDATE public.payouts
    SET status='paid',paid_at=now(),processed_by=auth.uid(),
        note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_payout_id;
  ELSE
    UPDATE public.payouts
    SET status='rejected',processed_by=auth.uid(),
        note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_payout_id;
  END IF;

  SELECT to_jsonb(p) INTO v_new FROM public.payouts p WHERE id=p_payout_id;
  PERFORM qamvio_private.write_admin_audit(
    'payout_'||p_action,'payouts',p_payout_id,v_old,v_new
  );
  RETURN p_action;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_process_payout(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_process_payout(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_process_payout(
  p_payout_id uuid,
  p_action text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_process_payout(p_payout_id,p_action,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_process_payout(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_process_payout(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_submit_cash_settlement(
  p_cash_handed_over bigint,
  p_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_expected bigint;
  v_settlement_id uuid;
  v_settlement_date date := (now() AT TIME ZONE 'Asia/Kabul')::date;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;
  IF p_cash_handed_over IS NULL OR p_cash_handed_over<0 THEN
    RAISE EXCEPTION 'Cash handed over cannot be negative';
  END IF;

  PERFORM 1 FROM public.riders WHERE user_id=auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Rider profile not found'; END IF;

  PERFORM 1 FROM public.deliveries
  WHERE rider_id=auth.uid() AND status='delivered' AND settlement_id IS NULL
  FOR UPDATE;

  SELECT coalesce(sum(cod_collected),0)::bigint INTO v_expected
  FROM public.deliveries
  WHERE rider_id=auth.uid() AND status='delivered' AND settlement_id IS NULL;

  IF v_expected<=0 THEN RAISE EXCEPTION 'No unsettled COD collections were found'; END IF;

  INSERT INTO public.rider_cash_settlements(
    rider_id,settlement_date,expected_cash,cash_handed_over,difference,status,note
  )
  VALUES (
    auth.uid(),v_settlement_date,v_expected,p_cash_handed_over,
    p_cash_handed_over-v_expected,'submitted',nullif(btrim(p_note),'')
  )
  RETURNING id INTO v_settlement_id;

  UPDATE public.deliveries
  SET settlement_id=v_settlement_id
  WHERE rider_id=auth.uid() AND status='delivered' AND settlement_id IS NULL;

  RETURN v_settlement_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_submit_cash_settlement(bigint,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_submit_cash_settlement(bigint,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_submit_cash_settlement(
  p_cash_handed_over bigint,
  p_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_submit_cash_settlement(p_cash_handed_over,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_rider_submit_cash_settlement(bigint,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_submit_cash_settlement(bigint,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_review_cash_settlement(
  p_settlement_id uuid,
  p_status text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_settlement public.rider_cash_settlements%ROWTYPE;
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status NOT IN ('verified','disputed') THEN RAISE EXCEPTION 'Status must be verified or disputed'; END IF;

  SELECT * INTO v_settlement
  FROM public.rider_cash_settlements
  WHERE id=p_settlement_id
  FOR UPDATE;
  IF NOT FOUND OR v_settlement.status<>'submitted' THEN
    RAISE EXCEPTION 'Only submitted settlements can be reviewed';
  END IF;
  IF p_status='verified' AND v_settlement.difference<>0 THEN
    RAISE EXCEPTION 'A settlement with a cash difference must be marked disputed';
  END IF;

  v_old := to_jsonb(v_settlement);
  UPDATE public.rider_cash_settlements
  SET status=p_status,
      verified_by=CASE WHEN p_status='verified' THEN auth.uid() ELSE NULL END,
      verified_at=CASE WHEN p_status='verified' THEN now() ELSE NULL END,
      note=coalesce(nullif(btrim(p_note),''),note)
  WHERE id=p_settlement_id;

  SELECT to_jsonb(s) INTO v_new FROM public.rider_cash_settlements s WHERE id=p_settlement_id;
  PERFORM qamvio_private.write_admin_audit(
    'rider_settlement_'||p_status,'rider_cash_settlements',p_settlement_id,v_old,v_new
  );
  RETURN p_status;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_review_cash_settlement(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_review_cash_settlement(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_review_cash_settlement(
  p_settlement_id uuid,
  p_status text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_review_cash_settlement(p_settlement_id,p_status,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_review_cash_settlement(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_review_cash_settlement(uuid,text,text) TO authenticated;

DO $$
BEGIN
  IF NOT has_function_privilege('authenticated','public.qm_place_order(uuid,uuid,jsonb,text)','EXECUTE')
     OR has_function_privilege('anon','public.qm_place_order(uuid,uuid,jsonb,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Order RPC grants are incorrect';
  END IF;
  IF NOT has_function_privilege('authenticated','public.qm_rider_update_delivery(uuid,text,bigint,text,text)','EXECUTE')
     OR has_function_privilege('anon','public.qm_rider_update_delivery(uuid,text,bigint,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Rider RPC grants are incorrect';
  END IF;
  IF NOT has_function_privilege('authenticated','public.qm_admin_process_payout(uuid,text,text)','EXECUTE')
     OR has_function_privilege('anon','public.qm_admin_process_payout(uuid,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Financial admin RPC grants are incorrect';
  END IF;
END;
$$;
