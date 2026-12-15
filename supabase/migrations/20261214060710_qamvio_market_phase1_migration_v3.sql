
-- =========================================================
-- QAMVIO MARKET - PHASE 1 - MIGRATION V3
-- Independent Supabase project
-- DO NOT RUN ON QAMVIO POS
-- =========================================================
BEGIN;

-- 1. USERS
CREATE TABLE public.users (
    id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE RESTRICT,
    full_name text NOT NULL DEFAULT '',
    phone text UNIQUE,
    language text NOT NULL DEFAULT 'ps'
        CHECK (language IN ('en','ps','fa','ur')),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT users_phone_e164_check
        CHECK (phone IS NULL OR phone ~ '^\\+[1-9][0-9]{1,14}$')
);

CREATE TABLE public.user_roles (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    role text NOT NULL CHECK (role IN ('buyer','seller','rider','admin')),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(user_id, role)
);
CREATE INDEX idx_user_roles_user_id ON public.user_roles(user_id);

-- 2. DELIVERY ZONES
CREATE TABLE public.delivery_zones (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    province text NOT NULL,
    district text NOT NULL,
    base_fee bigint NOT NULL DEFAULT 0 CHECK (base_fee >= 0),
    per_kg_fee bigint NOT NULL DEFAULT 0 CHECK (per_kg_fee >= 0),
    free_above bigint CHECK (free_above IS NULL OR free_above >= 0),
    min_order bigint NOT NULL DEFAULT 0 CHECK (min_order >= 0),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(province, district),
    UNIQUE(id, province, district)
);

-- 3. ADDRESSES
CREATE TABLE public.addresses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    label text,
    province text NOT NULL,
    district text NOT NULL,
    street text NOT NULL,
    lat numeric(10,7),
    lng numeric(10,7),
    zone_id uuid NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (lat IS NULL OR lat BETWEEN -90 AND 90),
    CHECK (lng IS NULL OR lng BETWEEN -180 AND 180),
    FOREIGN KEY(zone_id, province, district)
        REFERENCES public.delivery_zones(id, province, district)
        ON DELETE RESTRICT
);
CREATE INDEX idx_addresses_user ON public.addresses(user_id);
CREATE INDEX idx_addresses_zone ON public.addresses(zone_id);

-- 4. SHOPS
CREATE TABLE public.shops (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    name text NOT NULL,
    description text,
    logo_url text,
    district text NOT NULL,
    lat numeric(10,7),
    lng numeric(10,7),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','approved','suspended')),
    approved_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    approved_at timestamptz,
    commission_pct numeric(5,2) NOT NULL DEFAULT 0
        CHECK (commission_pct BETWEEN 0 AND 100),
    pos_branch_id text,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (lat IS NULL OR lat BETWEEN -90 AND 90),
    CHECK (lng IS NULL OR lng BETWEEN -180 AND 180),
    CHECK (
        (status = 'approved' AND approved_by IS NOT NULL AND approved_at IS NOT NULL)
        OR status <> 'approved'
    )
);
CREATE INDEX idx_shops_owner ON public.shops(owner_id);
CREATE INDEX idx_shops_status ON public.shops(status);

-- 5. CATEGORIES
CREATE TABLE public.categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_id uuid REFERENCES public.categories(id) ON DELETE RESTRICT,
    name_en text NOT NULL,
    name_ps text NOT NULL,
    name_fa text NOT NULL,
    name_ur text NOT NULL,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_categories_parent ON public.categories(parent_id);

-- 6. PRODUCTS
CREATE TABLE public.products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,
    category_id uuid REFERENCES public.categories(id) ON DELETE SET NULL,
    name text NOT NULL,
    description text,
    unit text NOT NULL DEFAULT 'piece'
        CHECK (unit IN ('piece','carton','kg')),
    price bigint NOT NULL CHECK (price >= 0),
    stock_qty numeric(14,3) NOT NULL DEFAULT 0
        CHECK (stock_qty >= 0),
    weight_kg numeric(12,3) NOT NULL DEFAULT 0
        CHECK (weight_kg >= 0),
    is_listed boolean NOT NULL DEFAULT true,
    pos_product_id text,
    updated_at timestamptz NOT NULL DEFAULT now(),
    deleted_at timestamptz
);
CREATE INDEX idx_products_shop_listed ON public.products(shop_id, is_listed);
CREATE INDEX idx_products_category ON public.products(category_id);
CREATE UNIQUE INDEX idx_products_pos_product
    ON public.products(shop_id, pos_product_id)
    WHERE pos_product_id IS NOT NULL;

-- 7. PRODUCT IMAGES
CREATE TABLE public.product_images (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
    url text NOT NULL,
    sort_order integer NOT NULL DEFAULT 0 CHECK (sort_order >= 0),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_product_images_product
    ON public.product_images(product_id, sort_order);

-- 8. ORDERS
CREATE TABLE public.orders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_no text NOT NULL UNIQUE DEFAULT
        ('QM-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12))),
    buyer_id uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,
    address_id uuid REFERENCES public.addresses(id) ON DELETE SET NULL,
    delivery_zone_id uuid NOT NULL
        REFERENCES public.delivery_zones(id) ON DELETE RESTRICT,
    delivery_address_label text,
    delivery_province text NOT NULL,
    delivery_district text NOT NULL,
    delivery_street text NOT NULL,
    delivery_lat numeric(10,7),
    delivery_lng numeric(10,7),
    status text NOT NULL DEFAULT 'placed'
        CHECK (status IN (
            'placed','accepted','preparing','ready',
            'out_for_delivery','delivered','cancelled','refunded'
        )),
    delivery_method text NOT NULL DEFAULT 'platform'
        CHECK (delivery_method = 'platform'),
    subtotal bigint NOT NULL CHECK (subtotal >= 0),
    delivery_fee bigint NOT NULL DEFAULT 0 CHECK (delivery_fee >= 0),
    discount bigint NOT NULL DEFAULT 0 CHECK (discount >= 0),
    total bigint NOT NULL CHECK (total >= 0),
    commission_pct numeric(5,2) NOT NULL
        CHECK (commission_pct BETWEEN 0 AND 100),
    commission_amount bigint NOT NULL CHECK (commission_amount >= 0),
    payment_method text NOT NULL DEFAULT 'cod'
        CHECK (payment_method = 'cod'),
    payment_status text NOT NULL DEFAULT 'unpaid'
        CHECK (payment_status IN ('unpaid','paid','refunded')),
    note text,
    cancel_reason text,
    cancelled_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    placed_at timestamptz NOT NULL DEFAULT now(),
    delivered_at timestamptz,
    UNIQUE(id, buyer_id, shop_id),
    CHECK (discount <= subtotal),
    CHECK (commission_amount <= subtotal),
    CHECK (total = subtotal + delivery_fee - discount),
    CHECK (
        status <> 'cancelled'
        OR (cancel_reason IS NOT NULL AND cancelled_by IS NOT NULL)
    ),
    CHECK (delivery_lat IS NULL OR delivery_lat BETWEEN -90 AND 90),
    CHECK (delivery_lng IS NULL OR delivery_lng BETWEEN -180 AND 180)
);
CREATE INDEX idx_orders_buyer_date ON public.orders(buyer_id, placed_at DESC);
CREATE INDEX idx_orders_shop_status ON public.orders(shop_id, status, placed_at DESC);
CREATE INDEX idx_orders_zone ON public.orders(delivery_zone_id);

-- 9. ORDER ITEMS
CREATE TABLE public.order_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    product_id uuid REFERENCES public.products(id) ON DELETE SET NULL,
    product_name text NOT NULL,
    unit text NOT NULL CHECK (unit IN ('piece','carton','kg')),
    unit_price bigint NOT NULL CHECK (unit_price >= 0),
    qty numeric(14,3) NOT NULL CHECK (qty > 0),
    weight_kg numeric(12,3) NOT NULL DEFAULT 0 CHECK (weight_kg >= 0),
    line_total bigint NOT NULL CHECK (line_total >= 0),
    created_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON COLUMN public.order_items.weight_kg IS
    'Per-unit weight in kilograms; total order-line weight is qty multiplied by weight_kg.';
CREATE INDEX idx_order_items_order ON public.order_items(order_id);
CREATE INDEX idx_order_items_product ON public.order_items(product_id);

-- 10. ORDER HISTORY
CREATE TABLE public.order_status_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    status text NOT NULL CHECK (status IN (
        'placed','accepted','preparing','ready',
        'out_for_delivery','delivered','cancelled','refunded'
    )),
    changed_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    note text,
    at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_order_history_order ON public.order_status_history(order_id, at);

-- 11. RIDERS
CREATE TABLE public.riders (
    user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE RESTRICT,
    vehicle_type text,
    vehicle_no text,
    zone_id uuid NOT NULL REFERENCES public.delivery_zones(id) ON DELETE RESTRICT,
    is_available boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_riders_zone ON public.riders(zone_id, is_available);

-- 12. RIDER CASH SETTLEMENTS
CREATE TABLE public.rider_cash_settlements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rider_id uuid NOT NULL REFERENCES public.riders(user_id) ON DELETE RESTRICT,
    settlement_date date NOT NULL DEFAULT ((now() AT TIME ZONE 'Asia/Kabul')::date),
    expected_cash bigint NOT NULL DEFAULT 0 CHECK (expected_cash >= 0),
    cash_handed_over bigint NOT NULL DEFAULT 0 CHECK (cash_handed_over >= 0),
    difference bigint GENERATED ALWAYS AS (cash_handed_over - expected_cash) STORED,
    status text NOT NULL DEFAULT 'submitted'
        CHECK (status IN ('submitted','verified','disputed')),
    verified_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    verified_at timestamptz,
    note text,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE(rider_id, settlement_date),
    CHECK (
        (status = 'verified' AND verified_by IS NOT NULL AND verified_at IS NOT NULL)
        OR status <> 'verified'
    )
);
CREATE INDEX idx_rider_settlements_date
    ON public.rider_cash_settlements(rider_id, settlement_date DESC);

-- 13. DELIVERIES
CREATE TABLE public.deliveries (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE RESTRICT,
    rider_id uuid REFERENCES public.riders(user_id) ON DELETE RESTRICT,
    settlement_id uuid REFERENCES public.rider_cash_settlements(id) ON DELETE RESTRICT,
    status text NOT NULL DEFAULT 'assigned'
        CHECK (status IN ('assigned','picked_up','delivered','failed')),
    cod_to_collect bigint NOT NULL DEFAULT 0 CHECK (cod_to_collect >= 0),
    cod_collected bigint NOT NULL DEFAULT 0
        CHECK (cod_collected >= 0 AND cod_collected <= cod_to_collect),
    picked_up_at timestamptz,
    delivered_at timestamptz,
    proof_photo_url text,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_deliveries_rider_status ON public.deliveries(rider_id, status);
CREATE INDEX idx_deliveries_settlement ON public.deliveries(settlement_id);

-- 14. PAYMENTS
CREATE TABLE public.payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE RESTRICT,
    method text NOT NULL DEFAULT 'cod' CHECK (method = 'cod'),
    amount bigint NOT NULL CHECK (amount >= 0),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','collected','failed','refunded')),
    provider_ref text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_payments_status ON public.payments(status);

-- 15. WALLET LEDGER
CREATE TABLE public.wallet_transactions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,
    order_id uuid REFERENCES public.orders(id) ON DELETE RESTRICT,
    type text NOT NULL CHECK (type IN (
        'sale','commission','delivery_fee','refund','payout','adjustment'
    )),
    amount bigint NOT NULL CHECK (
        (type = 'sale' AND amount > 0)
        OR (type = 'commission' AND amount < 0)
        OR (type = 'payout' AND amount < 0)
        OR (type = 'refund' AND amount < 0)
        OR (type = 'delivery_fee' AND amount <> 0)
        OR (type = 'adjustment' AND amount <> 0)
    ),
    description text,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_wallet_shop_date
    ON public.wallet_transactions(shop_id, created_at DESC);
CREATE INDEX idx_wallet_order ON public.wallet_transactions(order_id);
CREATE UNIQUE INDEX idx_wallet_order_sale_commission_delivery
    ON public.wallet_transactions(order_id, type)
    WHERE order_id IS NOT NULL AND type IN ('sale','commission','delivery_fee');

-- 16. WALLET BALANCE VIEW
CREATE VIEW public.shop_wallet_balances
WITH (security_invoker = true)
AS
SELECT shop_id, coalesce(sum(amount), 0)::bigint AS balance
FROM public.wallet_transactions
GROUP BY shop_id;

-- 17. PAYOUTS
CREATE TABLE public.payouts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,
    amount bigint NOT NULL CHECK (amount > 0),
    method text NOT NULL,
    status text NOT NULL DEFAULT 'requested'
        CHECK (status IN ('requested','paid','rejected')),
    requested_at timestamptz NOT NULL DEFAULT now(),
    paid_at timestamptz,
    processed_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    note text,
    CHECK ((status = 'paid' AND paid_at IS NOT NULL) OR status <> 'paid')
);
CREATE INDEX idx_payouts_shop_status ON public.payouts(shop_id, status);

-- 18. INVENTORY MOVEMENTS
CREATE TABLE public.inventory_movements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
    shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,
    order_id uuid REFERENCES public.orders(id) ON DELETE RESTRICT,
    movement_type text NOT NULL CHECK (movement_type IN (
        'restock','sale','return','adjustment','cancel_restock'
    )),
    qty_delta numeric(14,3) NOT NULL CHECK (qty_delta <> 0),
    note text,
    created_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_inventory_product_date
    ON public.inventory_movements(product_id, created_at DESC);
CREATE INDEX idx_inventory_shop_date
    ON public.inventory_movements(shop_id, created_at DESC);
CREATE INDEX idx_inventory_order ON public.inventory_movements(order_id);

-- 19. REFUNDS
CREATE TABLE public.refunds (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
    amount bigint NOT NULL CHECK (amount > 0),
    reason text NOT NULL,
    status text NOT NULL DEFAULT 'requested'
        CHECK (status IN ('requested','approved','rejected','processed')),
    requested_by uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    processed_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    requested_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz,
    note text
);
CREATE INDEX idx_refunds_order ON public.refunds(order_id);
CREATE INDEX idx_refunds_status ON public.refunds(status);

-- 19A. LINK WALLET ENTRIES TO PAYOUTS AND REFUNDS
ALTER TABLE public.wallet_transactions
    ADD COLUMN payout_id uuid REFERENCES public.payouts(id) ON DELETE RESTRICT,
    ADD COLUMN refund_id uuid REFERENCES public.refunds(id) ON DELETE RESTRICT,
    ADD CONSTRAINT wallet_payout_type_check CHECK (payout_id IS NULL OR type = 'payout'),
    ADD CONSTRAINT wallet_refund_type_check CHECK (refund_id IS NULL OR type = 'refund'),
    ADD CONSTRAINT wallet_one_source_check
        CHECK (NOT (payout_id IS NOT NULL AND refund_id IS NOT NULL));
CREATE UNIQUE INDEX idx_wallet_one_entry_per_payout
    ON public.wallet_transactions(payout_id) WHERE payout_id IS NOT NULL;
CREATE UNIQUE INDEX idx_wallet_one_entry_per_refund
    ON public.wallet_transactions(refund_id) WHERE refund_id IS NOT NULL;

-- 20. REVIEWS
CREATE TABLE public.reviews (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL UNIQUE,
    buyer_id uuid NOT NULL,
    shop_id uuid NOT NULL,
    rating integer NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment text,
    created_at timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY(order_id, buyer_id, shop_id)
        REFERENCES public.orders(id, buyer_id, shop_id)
        ON DELETE RESTRICT
);
CREATE INDEX idx_reviews_shop ON public.reviews(shop_id, created_at DESC);

-- 21. NOTIFICATIONS
CREATE TABLE public.notifications (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    title text NOT NULL,
    body text NOT NULL,
    is_read boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_notifications_user_unread
    ON public.notifications(user_id, is_read, created_at DESC);

-- 22. PLATFORM SETTINGS
CREATE TABLE public.platform_settings (
    key text PRIMARY KEY,
    value jsonb NOT NULL,
    updated_by uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.platform_settings(key, value)
VALUES
    ('currency', '"AFN"'::jsonb),
    ('payment_method', '"cod"'::jsonb),
    ('delivery_method', '"platform"'::jsonb),
    ('default_commission_pct', '0'::jsonb);

-- 23. ADMIN AUDIT LOGS
CREATE TABLE public.admin_audit_logs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_id uuid REFERENCES public.users(id) ON DELETE RESTRICT,
    action text NOT NULL,
    entity_table text NOT NULL,
    entity_id uuid,
    old_data jsonb,
    new_data jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_admin_audit_actor_date
    ON public.admin_audit_logs(actor_id, created_at DESC);
CREATE INDEX idx_admin_audit_entity
    ON public.admin_audit_logs(entity_table, entity_id);

-- 24. AUTOMATIC updated_at
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_products_updated_at
BEFORE UPDATE ON public.products
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_payments_updated_at
BEFORE UPDATE ON public.payments
FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- 25. AUTOMATIC INVENTORY HISTORY
-- Default movement_type is adjustment.
-- Trusted place_order function will set:
-- app.movement_type = 'sale'
-- app.order_id = the order UUID
-- Use SET LOCAL / set_config(..., true) in the same transaction.
CREATE OR REPLACE FUNCTION public.record_stock_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_delta numeric(14,3);
    v_type text;
    v_order_id uuid;
    v_setting text;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_delta := NEW.stock_qty;
    ELSE
        v_delta := NEW.stock_qty - OLD.stock_qty;
    END IF;

    IF v_delta = 0 THEN
        RETURN NEW;
    END IF;

    v_setting := nullif(current_setting('app.movement_type', true), '');
    v_type := coalesce(v_setting, 'adjustment');

    IF v_type NOT IN ('restock','sale','return','adjustment','cancel_restock') THEN
        RAISE EXCEPTION 'Invalid inventory movement type: %', v_type;
    END IF;

    v_order_id := nullif(current_setting('app.order_id', true), '')::uuid;

    IF v_type = 'sale' THEN
        IF v_order_id IS NULL THEN
            RAISE EXCEPTION 'Sale inventory movement requires an order_id';
        END IF;
        IF v_delta >= 0 THEN
            RAISE EXCEPTION 'Sale movement must decrease stock';
        END IF;
    END IF;

    IF v_type IN ('restock','return','cancel_restock') AND v_delta <= 0 THEN
        RAISE EXCEPTION 'This inventory movement type must increase stock';
    END IF;

    INSERT INTO public.inventory_movements (
        product_id, shop_id, order_id, movement_type, qty_delta, note, created_by
    )
    VALUES (
        NEW.id, NEW.shop_id, v_order_id, v_type, v_delta,
        'Automatic stock change', auth.uid()
    );

    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_products_stock_history
AFTER INSERT OR UPDATE OF stock_qty ON public.products
FOR EACH ROW EXECUTE FUNCTION public.record_stock_change();

-- 26. APPEND-ONLY PROTECTION
CREATE OR REPLACE FUNCTION public.reject_append_only_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    RAISE EXCEPTION 'Append-only table: mutation forbidden';
END;
$$;

CREATE TRIGGER trg_wallet_no_update_delete
BEFORE UPDATE OR DELETE ON public.wallet_transactions
FOR EACH ROW EXECUTE FUNCTION public.reject_append_only_mutation();
CREATE TRIGGER trg_inventory_no_update_delete
BEFORE UPDATE OR DELETE ON public.inventory_movements
FOR EACH ROW EXECUTE FUNCTION public.reject_append_only_mutation();
CREATE TRIGGER trg_order_history_no_update_delete
BEFORE UPDATE OR DELETE ON public.order_status_history
FOR EACH ROW EXECUTE FUNCTION public.reject_append_only_mutation();
CREATE TRIGGER trg_admin_audit_no_update_delete
BEFORE UPDATE OR DELETE ON public.admin_audit_logs
FOR EACH ROW EXECUTE FUNCTION public.reject_append_only_mutation();

CREATE TRIGGER trg_wallet_no_truncate
BEFORE TRUNCATE ON public.wallet_transactions
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_append_only_mutation();
CREATE TRIGGER trg_inventory_no_truncate
BEFORE TRUNCATE ON public.inventory_movements
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_append_only_mutation();
CREATE TRIGGER trg_order_history_no_truncate
BEFORE TRUNCATE ON public.order_status_history
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_append_only_mutation();
CREATE TRIGGER trg_admin_audit_no_truncate
BEFORE TRUNCATE ON public.admin_audit_logs
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_append_only_mutation();

REVOKE EXECUTE ON FUNCTION public.reject_append_only_mutation()
FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.record_stock_change()
FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.set_updated_at()
FROM PUBLIC, anon, authenticated;

-- 27. ENABLE RLS ON ALL TABLES
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_zones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.riders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.rider_cash_settlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallet_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payouts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;

-- 28. REVOKE ALL DIRECT TABLE AND VIEW ACCESS
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;

-- 29. DEFAULT PRIVILEGES FOR FUTURE OBJECTS
-- V3 baseline; V3.1 strengthens global defaults and PUBLIC revocations.
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    REVOKE ALL ON TABLES FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    REVOKE ALL ON SEQUENCES FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    REVOKE EXECUTE ON FUNCTIONS FROM anon, authenticated;

COMMIT;
-- =========================================================
-- END QAMVIO MARKET V3
-- =========================================================
