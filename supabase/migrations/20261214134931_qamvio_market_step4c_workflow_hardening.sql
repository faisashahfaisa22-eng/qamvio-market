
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

  SELECT a.* INTO v_address
  FROM public.addresses a
  WHERE a.id=p_address_id AND a.user_id=auth.uid()
  FOR UPDATE OF a;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery address not found for this buyer';
  END IF;

  SELECT z.* INTO v_zone
  FROM public.delivery_zones z
  WHERE z.id=v_address.zone_id AND z.is_active
  FOR SHARE OF z;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery zone is inactive or unavailable';
  END IF;
  IF lower(btrim(v_zone.province))<>lower(btrim(v_address.province))
     OR lower(btrim(v_zone.district))<>lower(btrim(v_address.district)) THEN
    RAISE EXCEPTION 'Address province and district do not match its delivery zone';
  END IF;

  SELECT s.* INTO v_shop
  FROM public.shops s
  WHERE s.id=p_shop_id AND s.status='approved'
  FOR SHARE OF s;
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

  FOR v_item IN
    SELECT x.product_id,x.qty
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid, qty numeric)
    ORDER BY x.product_id
  LOOP
    IF v_item.product_id IS NULL OR v_item.qty IS NULL OR v_item.qty='NaN'::numeric
       OR v_item.qty<=0 OR v_item.qty>1000000 OR v_item.qty<>round(v_item.qty,3) THEN
      RAISE EXCEPTION 'Invalid product or quantity in cart';
    END IF;

    SELECT p.* INTO v_product
    FROM public.products p
    WHERE p.id=v_item.product_id
      AND p.shop_id=p_shop_id
      AND p.is_listed
      AND p.deleted_at IS NULL
    FOR UPDATE OF p;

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
  VALUES (v_shop.owner_id,'New order received','A new order '||v_order_no||' has been placed.');

  RETURN QUERY
  SELECT v_order_id,v_order_no,v_subtotal::bigint,v_delivery_fee,
         (v_subtotal+v_delivery_fee)::bigint,'placed'::text;
END;
$$;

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
  VALUES (p_order_id,p_new_status,auth.uid(),coalesce(nullif(btrim(p_note),''),'Seller updated order'));

  INSERT INTO public.notifications(user_id,title,body)
  VALUES (v_order.buyer_id,'Order status updated',
          'Your order '||v_order.order_no||' is now '||replace(p_new_status,'_',' ')||'.');

  RETURN p_new_status;
END;
$$;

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
      WHERE bucket_id='delivery-proofs' AND name=p_proof_path AND owner_id=auth.uid()::text
    ) THEN
      RAISE EXCEPTION 'Delivery proof must be uploaded by this rider to the delivery-proofs bucket';
    END IF;

    UPDATE public.deliveries
    SET status='delivered',cod_collected=p_cod_collected,delivered_at=now(),proof_photo_url=p_proof_path
    WHERE id=p_delivery_id;
    UPDATE public.orders
    SET status='delivered',payment_status='paid',delivered_at=now()
    WHERE id=v_order.id;
    UPDATE public.payments
    SET status='collected',updated_at=now()
    WHERE order_id=v_order.id AND status='pending';

    IF EXISTS (SELECT 1 FROM public.wallet_transactions WHERE order_id=v_order.id AND type='sale') THEN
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
    UPDATE public.riders SET is_available=true WHERE user_id=auth.uid()
      AND NOT EXISTS (
        SELECT 1 FROM public.deliveries d
        WHERE d.rider_id=auth.uid() AND d.id<>p_delivery_id AND d.status IN ('assigned','picked_up')
      );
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
    UPDATE public.riders SET is_available=true WHERE user_id=auth.uid()
      AND NOT EXISTS (
        SELECT 1 FROM public.deliveries d
        WHERE d.rider_id=auth.uid() AND d.id<>p_delivery_id AND d.status IN ('assigned','picked_up')
      );
    RETURN 'failed';
  ELSE
    RAISE EXCEPTION 'Unsupported delivery status';
  END IF;
END;
$$;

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
    SELECT coalesce(balance,0) INTO v_balance FROM public.shop_wallet_balances WHERE shop_id=v_order.shop_id;
    v_balance := coalesce(v_balance,0);
    IF v_balance < v_refund.amount THEN
      RAISE EXCEPTION 'Shop wallet does not have enough available balance for this refund';
    END IF;
    SELECT coalesce(sum(amount),0)::bigint INTO v_refunded
    FROM public.refunds WHERE order_id=v_order.id AND status='processed';
    IF v_refunded + v_refund.amount > v_order.subtotal THEN
      RAISE EXCEPTION 'Processed refunds would exceed the order merchandise subtotal';
    END IF;
    INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description,refund_id)
    VALUES (v_order.shop_id,v_order.id,'refund',-v_refund.amount,'Buyer refund processed',v_refund.id);
    UPDATE public.refunds
    SET status='processed',processed_by=auth.uid(),processed_at=now(),
        note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  END IF;

  SELECT to_jsonb(r) INTO v_new FROM public.refunds r WHERE id=p_refund_id;
  PERFORM qamvio_private.write_admin_audit('refund_'||p_action,'refunds',p_refund_id,v_old,v_new);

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

  RETURN CASE p_action WHEN 'approve' THEN 'approved' WHEN 'reject' THEN 'rejected' ELSE 'processed' END;
END;
$$;
