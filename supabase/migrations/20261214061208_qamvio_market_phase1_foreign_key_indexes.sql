
-- QAMVIO MARKET ONLY. Supporting indexes for foreign-key lookups.
-- No data changes. DO NOT RUN ON QAMVIO POS.
BEGIN;

CREATE INDEX IF NOT EXISTS idx_addresses_zone_province_district
    ON public.addresses(zone_id, province, district);

CREATE INDEX IF NOT EXISTS idx_inventory_created_by
    ON public.inventory_movements(created_by);
CREATE INDEX IF NOT EXISTS idx_inventory_order_shop
    ON public.inventory_movements(order_id, shop_id);
CREATE INDEX IF NOT EXISTS idx_inventory_product_shop
    ON public.inventory_movements(product_id, shop_id);

CREATE INDEX IF NOT EXISTS idx_order_history_changed_by
    ON public.order_status_history(changed_by);

CREATE INDEX IF NOT EXISTS idx_orders_address
    ON public.orders(address_id);
CREATE INDEX IF NOT EXISTS idx_orders_cancelled_by
    ON public.orders(cancelled_by);

CREATE INDEX IF NOT EXISTS idx_payouts_processed_by
    ON public.payouts(processed_by);

CREATE INDEX IF NOT EXISTS idx_platform_settings_updated_by
    ON public.platform_settings(updated_by);

CREATE INDEX IF NOT EXISTS idx_refunds_processed_by
    ON public.refunds(processed_by);
CREATE INDEX IF NOT EXISTS idx_refunds_requested_by
    ON public.refunds(requested_by);

CREATE INDEX IF NOT EXISTS idx_reviews_order_buyer_shop
    ON public.reviews(order_id, buyer_id, shop_id);

CREATE INDEX IF NOT EXISTS idx_rider_settlements_verified_by
    ON public.rider_cash_settlements(verified_by);

CREATE INDEX IF NOT EXISTS idx_shops_approved_by
    ON public.shops(approved_by);

CREATE INDEX IF NOT EXISTS idx_wallet_order_shop
    ON public.wallet_transactions(order_id, shop_id);
CREATE INDEX IF NOT EXISTS idx_wallet_payout_shop
    ON public.wallet_transactions(payout_id, shop_id);
CREATE INDEX IF NOT EXISTS idx_wallet_refund_order
    ON public.wallet_transactions(refund_id, order_id);

COMMIT;
