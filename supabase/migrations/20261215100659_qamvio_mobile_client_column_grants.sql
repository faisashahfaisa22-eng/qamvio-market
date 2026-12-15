
-- Restore only the client privileges required by the QAMVIO mobile apps.
-- All affected tables already have RLS enabled and the existing policies remain authoritative.

-- Public marketplace reads are filtered by existing public-read RLS policies.
GRANT SELECT ON TABLE public.categories TO anon, authenticated;
GRANT SELECT ON TABLE public.delivery_zones TO anon, authenticated;
GRANT SELECT ON TABLE public.shops TO anon, authenticated;
GRANT SELECT ON TABLE public.products TO anon, authenticated;
GRANT SELECT ON TABLE public.product_images TO anon, authenticated;

-- Seller shop creation: expose only the columns used by the shop application form.
GRANT INSERT (owner_id, name, description, district)
  ON TABLE public.shops TO authenticated;

-- Seller product creation and editing. Stock, ownership, soft-delete, POS linkage,
-- and timestamps are intentionally excluded from direct UPDATE privileges.
GRANT INSERT (shop_id, category_id, name, description, unit, price, stock_qty, weight_kg, is_listed)
  ON TABLE public.products TO authenticated;
GRANT UPDATE (category_id, name, description, unit, price, weight_kg, is_listed)
  ON TABLE public.products TO authenticated;

-- Product image metadata. Storage object policies still restrict uploads to owned products.
GRANT INSERT (product_id, url, sort_order)
  ON TABLE public.product_images TO authenticated;

-- Sellers and buyers may read only orders they are party to, as enforced by RLS.
GRANT SELECT ON TABLE public.orders, public.order_items TO authenticated;

-- Buyer address CRUD is limited to the authenticated user's own rows by existing RLS.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.addresses TO authenticated;

-- A user may only change the read flag on their own notifications.
GRANT UPDATE (is_read) ON TABLE public.notifications TO authenticated;
