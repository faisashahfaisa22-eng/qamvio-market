# QAMVIO Live Supabase Security Audit

Audit date: 2026-12-16 (UTC)

## Scope

Read-only inspection of the connected QAMVIO Supabase production project:
- Supabase Security Advisor and Security Issues.
- Public-schema table RLS status, policies, and client grants.
- Private helper-function execution grants and selected function definitions.
- Public views and their RLS behavior.
- Remote migration ledger compared with the repository migration history.

No production rows, schema, Auth settings, or migration records were changed during this audit.

## Results

### Database access controls

- All 23 public application tables have Row Level Security enabled.
- No public application table was found with RLS disabled.
- Policies are present across all 23 application tables.
- The `anon` role has no direct table grants in the public schema.
- Neither `anon` nor `authenticated` can create objects in the `public` or `qamvio_private` schemas.
- Authenticated direct table grants are limited to:
  - `addresses`: SELECT, INSERT, UPDATE, DELETE.
  - `product_images`: SELECT, DELETE.
  - SELECT on `admin_audit_logs`, `categories`, `delivery_zones`, `inventory_movements`, `notifications`, `order_items`, `orders`, `payouts`, `platform_settings`, `products`, `rider_cash_settlements`, `riders`, `shop_wallet_balances`, `shops`, `user_roles`, `users`, and `wallet_transactions`.
  - No direct table grant was returned for the remaining public tables. RLS policies continue to determine which rows are visible or writable.

### Admin and privileged functions

- The public `qm_is_admin()` wrapper is SECURITY INVOKER and executable by authenticated users only.
- The private `qamvio_private.is_admin()` helper checks the Admin role and is not executable by `anon`.
- The private schema contains 61 SECURITY DEFINER functions. Of these, 59 are not executable by `anon`.
- The two private SECURITY DEFINER functions executable by `anon` are boolean visibility predicates:
  - `public_shop(uuid)` returns true only for an approved shop with an active owner who has the seller role.
  - `public_product(uuid)` returns true only for a listed, non-deleted product whose shop passes `public_shop`.
- The inventory stock-history trigger function `public.record_stock_change()` has an empty search path and is not executable directly by `anon` or `authenticated`; it runs as a trigger.
- The `public.rls_auto_enable()` event-trigger function uses `pg_catalog` as its search path and is not directly executable by client roles.

### Views and sensitive data

- The `shop_wallet_balances` view is configured with `security_invoker=true`.
- Anonymous users have no SELECT grant on this view; authenticated users have SELECT subject to the underlying policies.
- The reviewed policies scope orders to order parties or Admins, payouts to shop owners or Admins, and Admin audit-log reads to Admins.
- The `user_roles` table exposes self-read and Admin-read policies; there are no client INSERT, UPDATE, or DELETE policies that let a user grant themselves a role.

### Migration history

- The connected database reports 19 applied migration versions.
- The repository's `supabase/MIGRATION_HISTORY.md` records the same 19 versions.
- The first migration's original remote SQL is retained in `supabase/archive/`; its active local-replay version contains a documented guard for the pre-existing event-trigger function.
- No migration was applied as part of this audit.

### Supabase Security Advisor

The Security Advisor returned one warning:

- **Leaked Password Protection Disabled** — Supabase Auth is not currently checking new passwords against known compromised passwords.

Enable this in Supabase Dashboard under **Authentication → Password security**, if the project's plan supports the feature. Supabase documents availability and configuration at:
https://supabase.com/docs/guides/auth/password-security

This is a project-level Auth setting, not a database migration. It was not changed during this audit.

## Verification and limitations

- The live SQL checks returned 23/23 public tables with RLS enabled and zero public tables without RLS.
- No anonymous direct table grants were found in the public schema.
- Selected Admin, inventory-trigger, and public-catalog helper definitions were inspected.
- The existing pgTAP regression suites remain in `supabase/tests/`.
- This is a targeted configuration and access-control audit, not a full independent penetration test or a review of every line of every function.

## Release follow-up

1. Enable Leaked Password Protection if available on the project's plan.
2. Verify Buyer and Seller email redirect URLs and email-confirmation settings in the Supabase Dashboard.
3. Keep `qamvio_private` out of the exposed Data API schemas.
4. Before a future database push or reset, confirm all 19 migration versions are aligned using the Supabase CLI from a linked local checkout.


---

# Rider OTP security follow-up — 2026-12-18

## Fail-closed mitigation

The legacy `qamvio_private.rider_update_delivery` RPC previously allowed a Rider
to set a delivery to `delivered` after matching the COD amount, without
customer OTP verification.

A new migration replaces that legacy function so it rejects every
`p_new_status = 'delivered'` request and directs callers to the future
`qm_rider_complete_delivery` OTP-gated RPC. Pickup and failed-delivery
transitions remain available. The Rider ownership comparison uses
`IS DISTINCT FROM` to reject NULL ownership safely.

This is an interim security mitigation, **not completion of the OTP feature**.
Until a separately reviewed OTP migration and customer/Rider client integration
exist, delivery completion is intentionally unavailable through this legacy
RPC. No production migration has been applied by this change.

## Required before enabling OTP completion

- Provision a high-entropy server-side secret through Supabase Vault or an
  equivalent managed secret store; never embed it in a migration or source code.
- Implement per-delivery OTP issuance, customer-only retrieval, HMAC-based
  verification, expiration, single-use consumption, bounded attempts and
  rate-limited regeneration.
- Ensure failed attempts commit even when the submitted OTP is invalid.
- Make OTP verification, COD validation, delivery state transition and ledger
  writes atomic and concurrency-safe.
- Invalidate OTP on cancellation, failure, reassignment and completion.
- Add behavioral pgTAP tests using isolated Buyer, Rider and Admin identities,
  including incorrect/expired/replayed/cross-order OTPs, rate limits and
  concurrent completion.
- Run the full local migration replay, `supabase test db`, Flutter integration
  tests and Supabase Security Advisors before production rollout.

## Verification status

The regression suite in `supabase/tests/rider_delivery_otp_guard.sql`
contains 8 catalog/permission assertions. It has not been executed in this
change; CI must provide the actual result. These assertions do not replace
end-to-end OTP behavior tests.

## 2026-12-18 — OTP database implementation added to PR

A Vault-backed HMAC-derived six-digit OTP workflow has been added to the
feature branch. The Buyer can retrieve or rate-limited regenerate an OTP only
for their own active out-for-delivery order. The Rider completion RPC checks
the assigned Rider, order state, expiry, five-attempt cap, OTP, exact COD
amount, and optional Rider-owned proof before atomically completing delivery
and writing existing wallet/payment/history/notification records. Admin reset
requires a reason and writes the existing Admin audit log. Delivery
reassignment, failure, and completion invalidate the code.

OTP material is not stored as plaintext or as a standalone offline-verifiable
hash. A random per-delivery nonce is stored in a private RLS-enabled table;
the six-digit code is derived using HMAC and a high-entropy secret held in
Supabase Vault. Vault must be enabled in local and target Supabase environments.

The migration and 16 structural/permission pgTAP assertions have been added
to the feature PR. They have **not yet been executed**. End-to-end behavioral
tests with isolated Buyer/Rider/Admin sessions and concurrent completion
are still required before production rollout. The legacy completion RPC
remains fail-closed until the new migration is applied.
