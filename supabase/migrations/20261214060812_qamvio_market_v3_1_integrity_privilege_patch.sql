
-- =========================================================
-- QAMVIO MARKET - V3.1 INTEGRITY / PRIVILEGE PATCH
-- Apply only after QAMVIO Market Migration V3.
-- DO NOT RUN ON QAMVIO POS.
BEGIN;

-- Global defaults apply to objects created by the current migration owner.
ALTER DEFAULT PRIVILEGES
    REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES
    REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES
    REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated;

-- Schema-specific defaults add to global defaults, so secure public explicitly too.
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION public.set_updated_at(),
    public.record_stock_change(),
    public.reject_append_only_mutation()
FROM PUBLIC, anon, authenticated;

-- Correct E.164 pattern: one escaped plus sign, not two backslashes.
ALTER TABLE public.users
    DROP CONSTRAINT users_phone_e164_check;
ALTER TABLE public.users
    ADD CONSTRAINT users_phone_e164_check
    CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{1,14}$');

ALTER TABLE public.orders
    ADD CONSTRAINT orders_phase1_discount_zero CHECK (discount = 0);

-- Seller sale credit is merchandise subtotal only; delivery fee is platform income.
ALTER TABLE public.wallet_transactions
    ADD CONSTRAINT wallet_payout_link_check
        CHECK ((type = 'payout') = (payout_id IS NOT NULL)),
    ADD CONSTRAINT wallet_refund_link_check
        CHECK ((type = 'refund') = (refund_id IS NOT NULL)),
    ADD CONSTRAINT wallet_no_platform_delivery_fee CHECK (type <> 'delivery_fee'),
    ADD CONSTRAINT wallet_order_required
        CHECK (type NOT IN ('sale','commission','refund') OR order_id IS NOT NULL);

-- Enforce same-shop and same-order integrity in the ledger.
ALTER TABLE public.orders
    ADD CONSTRAINT orders_id_shop_unique UNIQUE (id, shop_id);
ALTER TABLE public.payouts
    ADD CONSTRAINT payouts_id_shop_unique UNIQUE (id, shop_id);
ALTER TABLE public.refunds
    ADD CONSTRAINT refunds_id_order_unique UNIQUE (id, order_id);

ALTER TABLE public.wallet_transactions
    ADD CONSTRAINT wallet_order_shop_fk
        FOREIGN KEY (order_id, shop_id)
        REFERENCES public.orders(id, shop_id) ON DELETE RESTRICT,
    ADD CONSTRAINT wallet_payout_shop_fk
        FOREIGN KEY (payout_id, shop_id)
        REFERENCES public.payouts(id, shop_id) ON DELETE RESTRICT,
    ADD CONSTRAINT wallet_refund_order_fk
        FOREIGN KEY (refund_id, order_id)
        REFERENCES public.refunds(id, order_id) ON DELETE RESTRICT;

-- Independent integrity checks for inventory audit records.
ALTER TABLE public.products
    ADD CONSTRAINT products_id_shop_unique UNIQUE (id, shop_id);

ALTER TABLE public.inventory_movements
    ADD CONSTRAINT inventory_product_shop_fk
        FOREIGN KEY (product_id, shop_id)
        REFERENCES public.products(id, shop_id) ON DELETE RESTRICT,
    ADD CONSTRAINT inventory_order_shop_fk
        FOREIGN KEY (order_id, shop_id)
        REFERENCES public.orders(id, shop_id) ON DELETE RESTRICT,
    ADD CONSTRAINT inventory_sale_check
        CHECK (movement_type <> 'sale' OR (order_id IS NOT NULL AND qty_delta < 0)),
    ADD CONSTRAINT inventory_positive_movement_check
        CHECK (movement_type NOT IN ('restock','return','cancel_restock') OR qty_delta > 0);

-- PostgreSQL numeric NaN can pass ordinary non-negative comparisons.
ALTER TABLE public.products
    ADD CONSTRAINT products_finite_stock_weight
    CHECK (stock_qty <> 'NaN'::numeric AND weight_kg <> 'NaN'::numeric);
ALTER TABLE public.order_items
    ADD CONSTRAINT order_items_finite_qty_weight
    CHECK (qty <> 'NaN'::numeric AND weight_kg <> 'NaN'::numeric);
ALTER TABLE public.inventory_movements
    ADD CONSTRAINT inventory_finite_delta CHECK (qty_delta <> 'NaN'::numeric);

COMMIT;
