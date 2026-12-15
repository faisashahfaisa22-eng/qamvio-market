
-- QAMVIO MARKET STEP 4H: scoped administrator read endpoints.

CREATE OR REPLACE FUNCTION qamvio_private.admin_dashboard_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_today timestamptz := date_trunc('day',now() AT TIME ZONE 'Asia/Kabul') AT TIME ZONE 'Asia/Kabul';
  v_result jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;

  SELECT jsonb_build_object(
    'currency',coalesce((SELECT value #>> '{}' FROM public.platform_settings WHERE key='currency'),'AFN'),
    'users_total',(SELECT count(*) FROM public.users),
    'buyers_total',(SELECT count(*) FROM public.user_roles WHERE role='buyer'),
    'sellers_total',(SELECT count(*) FROM public.user_roles WHERE role='seller'),
    'riders_total',(SELECT count(*) FROM public.user_roles WHERE role='rider'),
    'active_riders',(SELECT count(*) FROM public.riders r JOIN public.users u ON u.id=r.user_id WHERE r.is_available AND u.is_active),
    'shops_pending',(SELECT count(*) FROM public.shops WHERE status='pending'),
    'shops_approved',(SELECT count(*) FROM public.shops WHERE status='approved'),
    'shops_suspended',(SELECT count(*) FROM public.shops WHERE status='suspended'),
    'products_active',(SELECT count(*) FROM public.products WHERE is_listed AND deleted_at IS NULL),
    'orders_total',(SELECT count(*) FROM public.orders),
    'orders_today',(SELECT count(*) FROM public.orders WHERE placed_at>=v_today),
    'orders_in_progress',(SELECT count(*) FROM public.orders WHERE status IN ('placed','accepted','preparing','ready','out_for_delivery')),
    'orders_delivered',(SELECT count(*) FROM public.orders WHERE status='delivered'),
    'sales_today_afn',(SELECT coalesce(sum(total),0) FROM public.orders WHERE status='delivered' AND delivered_at>=v_today),
    'pending_refunds',(SELECT count(*) FROM public.refunds WHERE status IN ('requested','approved')),
    'pending_payouts',(SELECT count(*) FROM public.payouts WHERE status='requested'),
    'pending_payouts_afn',(SELECT coalesce(sum(amount),0) FROM public.payouts WHERE status='requested'),
    'submitted_rider_settlements',(SELECT count(*) FROM public.rider_cash_settlements WHERE status='submitted'),
    'unsettled_cod_afn',(SELECT coalesce(sum(cod_collected),0) FROM public.deliveries WHERE status='delivered' AND settlement_id IS NULL),
    'seller_wallet_liability_afn',(SELECT coalesce(sum(balance),0) FROM public.shop_wallet_balances WHERE balance>0),
    'hidden_reviews',(SELECT count(*) FROM public.reviews WHERE NOT is_visible)
  ) INTO v_result;

  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_dashboard_summary() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_dashboard_summary() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_dashboard_summary()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_dashboard_summary();
$$;
REVOKE ALL ON FUNCTION public.qm_admin_dashboard_summary() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_dashboard_summary() TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_users(
  p_search text DEFAULT NULL,
  p_role text DEFAULT NULL,
  p_is_active boolean DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  user_id uuid,full_name text,phone text,language text,is_active boolean,
  created_at timestamptz,roles text[]
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_role IS NOT NULL AND p_role NOT IN ('buyer','seller','rider','admin') THEN RAISE EXCEPTION 'Invalid role filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;

  RETURN QUERY
  SELECT u.id,u.full_name,u.phone,u.language,u.is_active,u.created_at,
         coalesce(array_agg(DISTINCT r.role ORDER BY r.role) FILTER (WHERE r.role IS NOT NULL),ARRAY[]::text[])
  FROM public.users u
  LEFT JOIN public.user_roles r ON r.user_id=u.id
  WHERE (p_is_active IS NULL OR u.is_active=p_is_active)
    AND (p_role IS NULL OR EXISTS(SELECT 1 FROM public.user_roles rx WHERE rx.user_id=u.id AND rx.role=p_role))
    AND (nullif(btrim(p_search),'') IS NULL OR u.full_name ILIKE '%'||btrim(p_search)||'%' OR coalesce(u.phone,'') ILIKE '%'||btrim(p_search)||'%')
  GROUP BY u.id
  ORDER BY u.created_at DESC,u.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_users(text,text,boolean,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_users(text,text,boolean,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_users(
  p_search text DEFAULT NULL,p_role text DEFAULT NULL,p_is_active boolean DEFAULT NULL,
  p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(user_id uuid,full_name text,phone text,language text,is_active boolean,created_at timestamptz,roles text[])
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_users(p_search,p_role,p_is_active,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_users(text,text,boolean,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_users(text,text,boolean,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_shops(
  p_status text DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  shop_id uuid,owner_id uuid,owner_name text,owner_phone text,shop_name text,
  description text,district text,status text,commission_pct numeric,
  approved_at timestamptz,created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('pending','approved','suspended') THEN RAISE EXCEPTION 'Invalid shop status filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;

  RETURN QUERY
  SELECT s.id,s.owner_id,u.full_name,u.phone,s.name,s.description,s.district,s.status,
         s.commission_pct,s.approved_at,s.created_at
  FROM public.shops s
  JOIN public.users u ON u.id=s.owner_id
  WHERE (p_status IS NULL OR s.status=p_status)
    AND (nullif(btrim(p_search),'') IS NULL OR s.name ILIKE '%'||btrim(p_search)||'%'
         OR s.district ILIKE '%'||btrim(p_search)||'%'
         OR u.full_name ILIKE '%'||btrim(p_search)||'%'
         OR coalesce(u.phone,'') ILIKE '%'||btrim(p_search)||'%')
  ORDER BY s.created_at DESC,s.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_shops(text,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_shops(text,text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_shops(
  p_status text DEFAULT NULL,p_search text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(shop_id uuid,owner_id uuid,owner_name text,owner_phone text,shop_name text,description text,district text,status text,commission_pct numeric,approved_at timestamptz,created_at timestamptz)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_shops(p_status,p_search,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_shops(text,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_shops(text,text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_orders(
  p_status text DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_from timestamptz DEFAULT NULL,
  p_to timestamptz DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  order_id uuid,order_no text,buyer_id uuid,buyer_name text,buyer_phone text,
  shop_id uuid,shop_name text,delivery_province text,delivery_district text,delivery_street text,
  status text,subtotal bigint,delivery_fee bigint,total bigint,commission_pct numeric,
  commission_amount bigint,payment_status text,placed_at timestamptz,delivered_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('placed','accepted','preparing','ready','out_for_delivery','delivered','cancelled','refunded') THEN
    RAISE EXCEPTION 'Invalid order status filter';
  END IF;
  IF p_from IS NOT NULL AND p_to IS NOT NULL AND p_to<p_from THEN RAISE EXCEPTION 'Invalid date range'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;

  RETURN QUERY
  SELECT o.id,o.order_no,o.buyer_id,b.full_name,b.phone,o.shop_id,s.name,
         o.delivery_province,o.delivery_district,o.delivery_street,o.status,
         o.subtotal,o.delivery_fee,o.total,o.commission_pct,o.commission_amount,
         o.payment_status,o.placed_at,o.delivered_at
  FROM public.orders o
  JOIN public.users b ON b.id=o.buyer_id
  JOIN public.shops s ON s.id=o.shop_id
  WHERE (p_status IS NULL OR o.status=p_status)
    AND (p_from IS NULL OR o.placed_at>=p_from)
    AND (p_to IS NULL OR o.placed_at<=p_to)
    AND (nullif(btrim(p_search),'') IS NULL OR o.order_no ILIKE '%'||btrim(p_search)||'%'
         OR b.full_name ILIKE '%'||btrim(p_search)||'%' OR s.name ILIKE '%'||btrim(p_search)||'%')
  ORDER BY o.placed_at DESC,o.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_orders(text,text,timestamptz,timestamptz,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_orders(text,text,timestamptz,timestamptz,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_orders(
  p_status text DEFAULT NULL,p_search text DEFAULT NULL,p_from timestamptz DEFAULT NULL,p_to timestamptz DEFAULT NULL,
  p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(order_id uuid,order_no text,buyer_id uuid,buyer_name text,buyer_phone text,shop_id uuid,shop_name text,delivery_province text,delivery_district text,delivery_street text,status text,subtotal bigint,delivery_fee bigint,total bigint,commission_pct numeric,commission_amount bigint,payment_status text,placed_at timestamptz,delivered_at timestamptz)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_orders(p_status,p_search,p_from,p_to,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_orders(text,text,timestamptz,timestamptz,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_orders(text,text,timestamptz,timestamptz,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_deliveries(
  p_status text DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  delivery_id uuid,order_id uuid,order_no text,rider_id uuid,rider_name text,rider_phone text,
  delivery_status text,cod_to_collect bigint,cod_collected bigint,proof_photo_path text,
  created_at timestamptz,picked_up_at timestamptz,delivered_at timestamptz,settlement_id uuid
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('assigned','picked_up','delivered','failed') THEN RAISE EXCEPTION 'Invalid delivery status filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;

  RETURN QUERY
  SELECT d.id,o.id,o.order_no,d.rider_id,r.full_name,r.phone,d.status,
         d.cod_to_collect,d.cod_collected,d.proof_photo_url,d.created_at,
         d.picked_up_at,d.delivered_at,d.settlement_id
  FROM public.deliveries d
  JOIN public.orders o ON o.id=d.order_id
  LEFT JOIN public.users r ON r.id=d.rider_id
  WHERE (p_status IS NULL OR d.status=p_status)
    AND (nullif(btrim(p_search),'') IS NULL OR o.order_no ILIKE '%'||btrim(p_search)||'%'
         OR r.full_name ILIKE '%'||btrim(p_search)||'%' OR coalesce(r.phone,'') ILIKE '%'||btrim(p_search)||'%')
  ORDER BY d.created_at DESC,d.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_deliveries(text,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_deliveries(text,text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_deliveries(
  p_status text DEFAULT NULL,p_search text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(delivery_id uuid,order_id uuid,order_no text,rider_id uuid,rider_name text,rider_phone text,delivery_status text,cod_to_collect bigint,cod_collected bigint,proof_photo_path text,created_at timestamptz,picked_up_at timestamptz,delivered_at timestamptz,settlement_id uuid)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_deliveries(p_status,p_search,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_deliveries(text,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_deliveries(text,text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_reviews(
  p_is_visible boolean DEFAULT NULL,
  p_rating integer DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  review_id uuid,order_id uuid,buyer_id uuid,buyer_name text,shop_id uuid,shop_name text,
  rating integer,comment text,is_visible boolean,created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_rating IS NOT NULL AND p_rating NOT BETWEEN 1 AND 5 THEN RAISE EXCEPTION 'Invalid rating filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;

  RETURN QUERY
  SELECT r.id,r.order_id,r.buyer_id,u.full_name,r.shop_id,s.name,
         r.rating,r.comment,r.is_visible,r.created_at
  FROM public.reviews r
  JOIN public.users u ON u.id=r.buyer_id
  JOIN public.shops s ON s.id=r.shop_id
  WHERE (p_is_visible IS NULL OR r.is_visible=p_is_visible)
    AND (p_rating IS NULL OR r.rating=p_rating)
    AND (nullif(btrim(p_search),'') IS NULL OR s.name ILIKE '%'||btrim(p_search)||'%'
         OR u.full_name ILIKE '%'||btrim(p_search)||'%' OR coalesce(r.comment,'') ILIKE '%'||btrim(p_search)||'%')
  ORDER BY r.created_at DESC,r.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_reviews(boolean,integer,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_reviews(boolean,integer,text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_reviews(
  p_is_visible boolean DEFAULT NULL,p_rating integer DEFAULT NULL,p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(review_id uuid,order_id uuid,buyer_id uuid,buyer_name text,shop_id uuid,shop_name text,rating integer,comment text,is_visible boolean,created_at timestamptz)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_reviews(p_is_visible,p_rating,p_search,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_reviews(boolean,integer,text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_reviews(boolean,integer,text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_refunds(
  p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(
  refund_id uuid,order_id uuid,order_no text,buyer_id uuid,buyer_name text,
  shop_id uuid,shop_name text,amount bigint,reason text,status text,
  requested_at timestamptz,processed_at timestamptz,requested_by uuid,processed_by uuid,note text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('requested','approved','rejected','processed') THEN RAISE EXCEPTION 'Invalid refund status filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;
  RETURN QUERY
  SELECT r.id,o.id,o.order_no,o.buyer_id,u.full_name,o.shop_id,s.name,
         r.amount,r.reason,r.status,r.requested_at,r.processed_at,r.requested_by,r.processed_by,r.note
  FROM public.refunds r
  JOIN public.orders o ON o.id=r.order_id
  JOIN public.users u ON u.id=o.buyer_id
  JOIN public.shops s ON s.id=o.shop_id
  WHERE p_status IS NULL OR r.status=p_status
  ORDER BY r.requested_at DESC,r.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_refunds(text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_refunds(text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_refunds(
  p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(refund_id uuid,order_id uuid,order_no text,buyer_id uuid,buyer_name text,shop_id uuid,shop_name text,amount bigint,reason text,status text,requested_at timestamptz,processed_at timestamptz,requested_by uuid,processed_by uuid,note text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_refunds(p_status,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_refunds(text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_refunds(text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_payouts(
  p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(
  payout_id uuid,shop_id uuid,shop_name text,owner_id uuid,owner_name text,owner_phone text,
  amount bigint,method text,status text,requested_at timestamptz,paid_at timestamptz,
  processed_by uuid,note text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('requested','paid','rejected') THEN RAISE EXCEPTION 'Invalid payout status filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;
  RETURN QUERY
  SELECT p.id,s.id,s.name,u.id,u.full_name,u.phone,p.amount,p.method,p.status,
         p.requested_at,p.paid_at,p.processed_by,p.note
  FROM public.payouts p
  JOIN public.shops s ON s.id=p.shop_id
  JOIN public.users u ON u.id=s.owner_id
  WHERE p_status IS NULL OR p.status=p_status
  ORDER BY p.requested_at DESC,p.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_payouts(text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_payouts(text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_payouts(
  p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(payout_id uuid,shop_id uuid,shop_name text,owner_id uuid,owner_name text,owner_phone text,amount bigint,method text,status text,requested_at timestamptz,paid_at timestamptz,processed_by uuid,note text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_payouts(p_status,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_payouts(text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_payouts(text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_list_rider_settlements(
  p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(
  settlement_id uuid,rider_id uuid,rider_name text,rider_phone text,settlement_date date,
  expected_cash bigint,cash_handed_over bigint,difference bigint,status text,
  verified_by uuid,verified_at timestamptz,note text,created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('submitted','verified','disputed') THEN RAISE EXCEPTION 'Invalid settlement status filter'; END IF;
  IF p_limit<1 OR p_limit>100 OR p_offset<0 THEN RAISE EXCEPTION 'Invalid pagination'; END IF;
  RETURN QUERY
  SELECT rs.id,rs.rider_id,u.full_name,u.phone,rs.settlement_date,
         rs.expected_cash,rs.cash_handed_over,rs.difference,rs.status,
         rs.verified_by,rs.verified_at,rs.note,rs.created_at
  FROM public.rider_cash_settlements rs
  JOIN public.users u ON u.id=rs.rider_id
  WHERE p_status IS NULL OR rs.status=p_status
  ORDER BY rs.created_at DESC,rs.id
  LIMIT p_limit OFFSET p_offset;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_list_rider_settlements(text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_list_rider_settlements(text,integer,integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_list_rider_settlements(
  p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
)
RETURNS TABLE(settlement_id uuid,rider_id uuid,rider_name text,rider_phone text,settlement_date date,expected_cash bigint,cash_handed_over bigint,difference bigint,status text,verified_by uuid,verified_at timestamptz,note text,created_at timestamptz)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT * FROM qamvio_private.admin_list_rider_settlements(p_status,p_limit,p_offset);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_list_rider_settlements(text,integer,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_list_rider_settlements(text,integer,integer) TO authenticated;

DO $$
BEGIN
  IF has_function_privilege('anon','public.qm_admin_dashboard_summary()','EXECUTE')
     OR has_function_privilege('anon','public.qm_admin_list_users(text,text,boolean,integer,integer)','EXECUTE')
     OR has_function_privilege('anon','public.qm_admin_list_orders(text,text,timestamptz,timestamptz,integer,integer)','EXECUTE')
     OR has_function_privilege('anon','public.qm_admin_list_deliveries(text,text,integer,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous role can execute an admin read endpoint';
  END IF;
  IF NOT has_function_privilege('authenticated','public.qm_admin_dashboard_summary()','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.qm_admin_list_orders(text,text,timestamptz,timestamptz,integer,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'Admin read endpoint grant missing for authenticated';
  END IF;
END;
$$;
