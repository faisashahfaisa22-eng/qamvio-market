-- QAMVIO MARKET ONLY. Never run on QAMVIO POS.
-- STEP 3 REPLACEMENT DRAFT / NOT EXECUTED.
-- Run once AFTER original V3 and V3.1 patch; do NOT run old Step 3.
-- Use the same trusted migration/table owner role. Never expose qamvio_private
-- in Supabase Data API settings. Direct application roles are anon/authenticated.
-- Multiple app roles are additive. Deactivated users retain only public catalogue.
BEGIN;
CREATE SCHEMA qamvio_private;
REVOKE ALL ON SCHEMA qamvio_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA qamvio_private TO anon, authenticated;
REVOKE CREATE ON SCHEMA public FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA public TO anon, authenticated;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, anon, authenticated;
-- Assumes no prior Step 3 and no inherited extra privileges. Fail on policy collisions.
-- Helpers run as trusted owner and deliberately bypass RLS on the base tables.

CREATE FUNCTION qamvio_private.active_user() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.users u WHERE u.id = auth.uid() AND u.is_active);
$$;
REVOKE ALL ON FUNCTION qamvio_private.active_user() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.active_user() TO authenticated;

CREATE FUNCTION qamvio_private.has_role(p_role text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.users u JOIN public.user_roles r ON r.user_id=u.id
WHERE u.id=auth.uid() AND u.is_active AND r.role=p_role);
$$;
REVOKE ALL ON FUNCTION qamvio_private.has_role(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.has_role(text) TO authenticated;

CREATE FUNCTION qamvio_private.is_admin() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT qamvio_private.has_role('admin');
$$;
REVOKE ALL ON FUNCTION qamvio_private.is_admin() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.is_admin() TO authenticated;

CREATE FUNCTION qamvio_private.owns_shop(p_shop uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT qamvio_private.has_role('seller') AND EXISTS
(SELECT 1 FROM public.shops s WHERE s.id=p_shop AND s.owner_id=auth.uid());
$$;
REVOKE ALL ON FUNCTION qamvio_private.owns_shop(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.owns_shop(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.can_edit_shop(p_shop uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT qamvio_private.owns_shop(p_shop) AND EXISTS
(SELECT 1 FROM public.shops s WHERE s.id=p_shop AND s.status IN ('pending','approved'));
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_edit_shop(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_edit_shop(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.owns_product(p_product uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.products p WHERE p.id=p_product
AND qamvio_private.owns_shop(p.shop_id));
$$;
REVOKE ALL ON FUNCTION qamvio_private.owns_product(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.owns_product(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.can_edit_product(p_product uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.products p WHERE p.id=p_product AND p.deleted_at IS NULL
AND (qamvio_private.can_edit_shop(p.shop_id) OR qamvio_private.is_admin()));
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_edit_product(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_edit_product(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.public_shop(p_shop uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.shops s JOIN public.users u ON u.id=s.owner_id
WHERE s.id=p_shop AND s.status='approved' AND u.is_active
AND EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id=u.id AND r.role='seller'));
$$;
REVOKE ALL ON FUNCTION qamvio_private.public_shop(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.public_shop(uuid) TO anon, authenticated;

CREATE FUNCTION qamvio_private.public_product(p_product uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.products p WHERE p.id=p_product
AND p.is_listed AND p.deleted_at IS NULL AND qamvio_private.public_shop(p.shop_id));
$$;
REVOKE ALL ON FUNCTION qamvio_private.public_product(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.public_product(uuid) TO anon, authenticated;

CREATE FUNCTION qamvio_private.order_party(p_order uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS (SELECT 1 FROM public.orders o WHERE o.id=p_order AND
((o.buyer_id=auth.uid() AND qamvio_private.has_role('buyer')) OR qamvio_private.owns_shop(o.shop_id)));
$$;
REVOKE ALL ON FUNCTION qamvio_private.order_party(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.order_party(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.can_review(p_order uuid, p_shop uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT qamvio_private.has_role('buyer') AND EXISTS
(SELECT 1 FROM public.orders o WHERE o.id=p_order AND o.buyer_id=auth.uid() AND o.shop_id=p_shop AND o.status='delivered');
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_review(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_review(uuid, uuid) TO authenticated;

-- Approved shop profiles are locked until a later admin re-approval workflow exists.
CREATE FUNCTION qamvio_private.can_edit_shop_profile(p_shop uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT qamvio_private.owns_shop(p_shop) AND EXISTS
(SELECT 1 FROM public.shops s WHERE s.id=p_shop AND s.status='pending');
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_edit_shop_profile(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_edit_shop_profile(uuid) TO authenticated;

-- These helpers inspect protected columns without granting those columns to clients.
CREATE FUNCTION qamvio_private.is_assigned_rider(p_delivery uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT qamvio_private.has_role('rider') AND EXISTS
(SELECT 1 FROM public.deliveries d WHERE d.id=p_delivery AND d.rider_id=auth.uid());
$$;
REVOKE ALL ON FUNCTION qamvio_private.is_assigned_rider(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.is_assigned_rider(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.review_party(p_review uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT EXISTS
(SELECT 1 FROM public.reviews r WHERE r.id=p_review AND
 ((r.buyer_id=auth.uid() AND qamvio_private.has_role('buyer')) OR qamvio_private.owns_shop(r.shop_id)));
$$;
REVOKE ALL ON FUNCTION qamvio_private.review_party(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.review_party(uuid) TO authenticated;

-- Enable RLS on all 23 tables. Keep owner bypass for the reviewed private helpers.
-- No blanket admin ALL policy: explicit SELECT and narrow permitted writes.

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.users FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.user_roles FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.delivery_zones ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.delivery_zones FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.addresses FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.shops ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.shops FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.categories FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.products FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.product_images FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.orders FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.order_items FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.order_status_history FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.riders ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.riders FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.rider_cash_settlements ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.rider_cash_settlements FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.deliveries ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.deliveries FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.payments FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.wallet_transactions ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.wallet_transactions FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.payouts ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.payouts FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.inventory_movements ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.inventory_movements FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.refunds ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.refunds FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.reviews FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.notifications FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.platform_settings FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;
CREATE POLICY qm_admin_read ON public.admin_audit_logs FOR SELECT TO authenticated USING ((SELECT qamvio_private.is_admin()));

CREATE POLICY qm_self_read ON public.users FOR SELECT TO authenticated USING (id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_update ON public.users FOR UPDATE TO authenticated USING (id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user())) WITH CHECK (id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_read ON public.user_roles FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_read ON public.addresses FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_insert ON public.addresses FOR INSERT TO authenticated WITH CHECK (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_update ON public.addresses FOR UPDATE TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user())) WITH CHECK (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_delete ON public.addresses FOR DELETE TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_public_read ON public.delivery_zones FOR SELECT TO anon, authenticated USING (is_active);

CREATE POLICY qm_public_read ON public.categories FOR SELECT TO anon, authenticated USING (is_active);

CREATE POLICY qm_public_read ON public.shops FOR SELECT TO anon, authenticated USING (qamvio_private.public_shop(id));

CREATE POLICY qm_owner_read ON public.shops FOR SELECT TO authenticated USING (qamvio_private.owns_shop(id));

CREATE POLICY qm_seller_insert ON public.shops FOR INSERT TO authenticated WITH CHECK ((SELECT qamvio_private.has_role('seller')) AND owner_id=(SELECT auth.uid()));

CREATE POLICY qm_edit ON public.shops FOR UPDATE TO authenticated USING (qamvio_private.can_edit_shop_profile(id) OR (SELECT qamvio_private.is_admin())) WITH CHECK (qamvio_private.can_edit_shop_profile(id) OR (SELECT qamvio_private.is_admin()));

CREATE POLICY qm_public_read ON public.products FOR SELECT TO anon, authenticated USING (qamvio_private.public_product(id));

CREATE POLICY qm_owner_read ON public.products FOR SELECT TO authenticated USING (qamvio_private.owns_shop(shop_id));

CREATE POLICY qm_create ON public.products FOR INSERT TO authenticated WITH CHECK ((qamvio_private.can_edit_shop(shop_id) OR (SELECT qamvio_private.is_admin())) AND stock_qty=0 AND deleted_at IS NULL);

CREATE POLICY qm_edit ON public.products FOR UPDATE TO authenticated USING ((qamvio_private.can_edit_shop(shop_id) OR (SELECT qamvio_private.is_admin())) AND deleted_at IS NULL) WITH CHECK ((qamvio_private.can_edit_shop(shop_id) OR (SELECT qamvio_private.is_admin())) AND deleted_at IS NULL);

CREATE POLICY qm_public_read ON public.product_images FOR SELECT TO anon, authenticated USING (qamvio_private.public_product(product_id));

CREATE POLICY qm_owner_read ON public.product_images FOR SELECT TO authenticated USING (qamvio_private.owns_product(product_id));

CREATE POLICY qm_edit_insert ON public.product_images FOR INSERT TO authenticated WITH CHECK (qamvio_private.can_edit_product(product_id));

CREATE POLICY qm_edit_update ON public.product_images FOR UPDATE TO authenticated USING (qamvio_private.can_edit_product(product_id)) WITH CHECK (qamvio_private.can_edit_product(product_id));

CREATE POLICY qm_edit_delete ON public.product_images FOR DELETE TO authenticated USING (qamvio_private.can_edit_product(product_id));

CREATE POLICY qm_party_read ON public.orders FOR SELECT TO authenticated USING (qamvio_private.order_party(id));

CREATE POLICY qm_party_read ON public.order_items FOR SELECT TO authenticated USING (qamvio_private.order_party(order_id));

CREATE POLICY qm_party_read ON public.order_status_history FOR SELECT TO authenticated USING (qamvio_private.order_party(order_id));

CREATE POLICY qm_party_read ON public.payments FOR SELECT TO authenticated USING (qamvio_private.order_party(order_id));

CREATE POLICY qm_party_read ON public.refunds FOR SELECT TO authenticated USING (qamvio_private.order_party(order_id));

CREATE POLICY qm_party_read ON public.deliveries FOR SELECT TO authenticated USING (qamvio_private.order_party(order_id));

CREATE POLICY qm_rider_read ON public.deliveries FOR SELECT TO authenticated USING (qamvio_private.is_assigned_rider(id));

CREATE POLICY qm_rider_read ON public.riders FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.has_role('rider')));

CREATE POLICY qm_rider_read ON public.rider_cash_settlements FOR SELECT TO authenticated USING (rider_id=(SELECT auth.uid()) AND (SELECT qamvio_private.has_role('rider')));

CREATE POLICY qm_owner_read ON public.wallet_transactions FOR SELECT TO authenticated USING (qamvio_private.owns_shop(shop_id));

CREATE POLICY qm_owner_read ON public.payouts FOR SELECT TO authenticated USING (qamvio_private.owns_shop(shop_id));

CREATE POLICY qm_owner_read ON public.inventory_movements FOR SELECT TO authenticated USING (qamvio_private.owns_shop(shop_id));

CREATE POLICY qm_public_read ON public.reviews FOR SELECT TO anon, authenticated USING (qamvio_private.public_shop(shop_id));

CREATE POLICY qm_party_read ON public.reviews FOR SELECT TO authenticated USING (qamvio_private.review_party(id));

CREATE POLICY qm_buyer_insert ON public.reviews FOR INSERT TO authenticated WITH CHECK (qamvio_private.can_review(order_id,shop_id));

CREATE POLICY qm_self_read ON public.notifications FOR SELECT TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

CREATE POLICY qm_self_update ON public.notifications FOR UPDATE TO authenticated USING (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user())) WITH CHECK (user_id=(SELECT auth.uid()) AND (SELECT qamvio_private.active_user()));

-- Shared table grants: SELECT * is intentionally unavailable on restricted tables.
-- Flutter must use explicit column projections. No direct profile creation/phone writes.
-- No direct stock, soft-delete, approval, finance, role or sensitive admin writes.

GRANT SELECT (id, name, description, logo_url, district, lat, lng, status, created_at) ON public.shops TO anon, authenticated;

GRANT SELECT (id, shop_id, category_id, name, description, unit, price, stock_qty, weight_kg, is_listed, updated_at, deleted_at) ON public.products TO anon, authenticated;

GRANT SELECT (id, product_id, url, sort_order, created_at) ON public.product_images TO anon, authenticated;

GRANT SELECT (id, name, province, district, base_fee, per_kg_fee, free_above, min_order, is_active, created_at) ON public.delivery_zones TO anon, authenticated;

GRANT SELECT (id, parent_id, name_en, name_ps, name_fa, name_ur, is_active, created_at) ON public.categories TO anon, authenticated;

GRANT SELECT (id, shop_id, rating, comment, created_at) ON public.reviews TO anon, authenticated;

GRANT SELECT ON public.users TO authenticated;

GRANT SELECT ON public.user_roles TO authenticated;

GRANT SELECT ON public.addresses TO authenticated;

GRANT SELECT ON public.riders TO authenticated;

GRANT SELECT ON public.rider_cash_settlements TO authenticated;

GRANT SELECT ON public.wallet_transactions TO authenticated;

GRANT SELECT ON public.payouts TO authenticated;

GRANT SELECT ON public.inventory_movements TO authenticated;

GRANT SELECT ON public.notifications TO authenticated;

GRANT SELECT ON public.platform_settings TO authenticated;

GRANT SELECT ON public.admin_audit_logs TO authenticated;

GRANT SELECT ON public.shop_wallet_balances TO authenticated;

GRANT SELECT (id, order_no, shop_id, status, delivery_method, subtotal, delivery_fee, discount, total, payment_method, payment_status, placed_at, delivered_at, cancel_reason) ON public.orders TO authenticated;

GRANT SELECT (id, order_id, product_id, product_name, unit, unit_price, qty, weight_kg, line_total, created_at) ON public.order_items TO authenticated;

GRANT SELECT (id, order_id, status, at) ON public.order_status_history TO authenticated;

GRANT SELECT (id, order_id, status, cod_to_collect, cod_collected, picked_up_at, delivered_at, created_at) ON public.deliveries TO authenticated;

GRANT SELECT (id, order_id, method, amount, status, created_at, updated_at) ON public.payments TO authenticated;

GRANT SELECT (id, order_id, amount, reason, status, requested_at, processed_at) ON public.refunds TO authenticated;

GRANT UPDATE (full_name, language) ON public.users TO authenticated;

GRANT INSERT (user_id, label, province, district, street, lat, lng, zone_id) ON public.addresses TO authenticated;

GRANT UPDATE (label, province, district, street, lat, lng, zone_id) ON public.addresses TO authenticated;

GRANT DELETE ON public.addresses TO authenticated;

GRANT INSERT (owner_id, name, description, logo_url, district, lat, lng) ON public.shops TO authenticated;

GRANT UPDATE (name, description, logo_url, district, lat, lng) ON public.shops TO authenticated;

GRANT INSERT (shop_id, category_id, name, description, unit, price, weight_kg, is_listed) ON public.products TO authenticated;

GRANT UPDATE (category_id, name, description, price, weight_kg, is_listed) ON public.products TO authenticated;

GRANT INSERT (product_id, url, sort_order) ON public.product_images TO authenticated;

GRANT UPDATE (url, sort_order) ON public.product_images TO authenticated;

GRANT DELETE ON public.product_images TO authenticated;

GRANT INSERT (order_id, buyer_id, shop_id, rating, comment) ON public.reviews TO authenticated;

GRANT UPDATE (is_read) ON public.notifications TO authenticated;

-- Read projections for fields not shared by every authenticated application role.
-- Public RPC wrappers are SECURITY INVOKER; private implementations check caller.
-- No write RPCs in Step 3. Keep qamvio_private out of exposed schemas.

CREATE FUNCTION qamvio_private.shop_details(p_shop uuid) RETURNS TABLE (id uuid, owner_id uuid, status text, commission_pct numeric, approved_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT s.id,s.owner_id,s.status,s.commission_pct,s.approved_at FROM public.shops s WHERE s.id=p_shop
AND (qamvio_private.owns_shop(s.id) OR qamvio_private.is_admin());
$$;
REVOKE ALL ON FUNCTION qamvio_private.shop_details(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.shop_details(uuid) TO authenticated;

CREATE FUNCTION public.qm_shop_details(p_shop uuid) RETURNS TABLE (id uuid, owner_id uuid, status text, commission_pct numeric, approved_at timestamptz)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT * FROM qamvio_private.shop_details(p_shop);
$$;
REVOKE ALL ON FUNCTION public.qm_shop_details(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_shop_details(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.order_financials(p_order uuid) RETURNS TABLE (order_id uuid, commission_pct numeric, commission_amount bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT o.id,o.commission_pct,o.commission_amount FROM public.orders o WHERE o.id=p_order
AND (qamvio_private.owns_shop(o.shop_id) OR qamvio_private.is_admin());
$$;
REVOKE ALL ON FUNCTION qamvio_private.order_financials(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.order_financials(uuid) TO authenticated;

CREATE FUNCTION public.qm_order_financials(p_order uuid) RETURNS TABLE (order_id uuid, commission_pct numeric, commission_amount bigint)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT * FROM qamvio_private.order_financials(p_order);
$$;
REVOKE ALL ON FUNCTION public.qm_order_financials(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_order_financials(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.order_address(p_order uuid) RETURNS TABLE (order_id uuid, address_label text, province text, district text, street text, lat numeric, lng numeric, note text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT o.id,o.delivery_address_label,o.delivery_province,o.delivery_district,o.delivery_street,o.delivery_lat,o.delivery_lng,o.note
FROM public.orders o WHERE o.id=p_order AND ((o.buyer_id=auth.uid() AND qamvio_private.has_role('buyer')) OR qamvio_private.is_admin());
$$;
REVOKE ALL ON FUNCTION qamvio_private.order_address(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.order_address(uuid) TO authenticated;

CREATE FUNCTION public.qm_order_address(p_order uuid) RETURNS TABLE (order_id uuid, address_label text, province text, district text, street text, lat numeric, lng numeric, note text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT * FROM qamvio_private.order_address(p_order);
$$;
REVOKE ALL ON FUNCTION public.qm_order_address(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_order_address(uuid) TO authenticated;

CREATE FUNCTION qamvio_private.rider_order_details() RETURNS TABLE (delivery_id uuid, order_id uuid, order_no text, shop_id uuid, province text, district text, street text, lat numeric, lng numeric, cod_to_collect bigint, delivery_status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT d.id,o.id,o.order_no,o.shop_id,o.delivery_province,o.delivery_district,o.delivery_street,o.delivery_lat,o.delivery_lng,d.cod_to_collect,d.status
FROM public.deliveries d JOIN public.orders o ON o.id=d.order_id WHERE d.status IN ('assigned','picked_up')
AND o.status NOT IN ('cancelled','refunded','delivered')
AND ((d.rider_id=auth.uid() AND qamvio_private.has_role('rider')) OR qamvio_private.is_admin());
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_order_details() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_order_details() TO authenticated;

CREATE FUNCTION public.qm_rider_order_details() RETURNS TABLE (delivery_id uuid, order_id uuid, order_no text, shop_id uuid, province text, district text, street text, lat numeric, lng numeric, cod_to_collect bigint, delivery_status text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT * FROM qamvio_private.rider_order_details();
$$;
REVOKE ALL ON FUNCTION public.qm_rider_order_details() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_order_details() TO authenticated;

CREATE FUNCTION qamvio_private.my_shops() RETURNS TABLE (id uuid, name text, status text, commission_pct numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
SELECT s.id,s.name,s.status,s.commission_pct FROM public.shops s WHERE qamvio_private.owns_shop(s.id);
$$;
REVOKE ALL ON FUNCTION qamvio_private.my_shops() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.my_shops() TO authenticated;

CREATE FUNCTION public.qm_my_shops() RETURNS TABLE (id uuid, name text, status text, commission_pct numeric)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
SELECT * FROM qamvio_private.my_shops();
$$;
REVOKE ALL ON FUNCTION public.qm_my_shops() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_my_shops() TO authenticated;

COMMIT;
-- END. No direct writes to orders, finance, roles, inventory, riders or audit logs.
-- Deferred to Step 4: profile registration, verified phone sync, role/admin bootstrap,
-- stock adjustment, soft deletion, approvals, category/zone/settings administration,
-- financial workflows, review moderation, broader scoped Admin read endpoints.
-- Storage bucket policies and API settings must be reviewed separately.