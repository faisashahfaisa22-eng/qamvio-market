# QAMVIO scale-readiness plan: 5,000 seller accounts

## Current measured baseline (22 Dec 2026)

- Seller-role accounts: 5
- Shops: 4 (3 approved, 0 pending, 1 suspended)
- Products: 8
- Orders: 7
- Rider records: 3
- PostgreSQL database size: 16 MB

These figures are a baseline only. They are far too small to extrapolate throughput or guarantee capacity for 5,000 sellers. PostgreSQL database size does not include Supabase Storage objects, egress, realtime traffic, Edge Function usage, or push-notification provider quotas.

## Guardrails

1. Keep COD disabled. Keep HesabPay integration deferred until separately approved and tested.
2. Keep the four apps separate: Market/Buyer, Seller, Rider, Admin.
3. Never expose service-role keys, signing keys, FCM service-account JSON, or webhook secrets in Flutter apps or public source.
4. Preserve RLS and the private schema. Do not consolidate permissive policies without proving that admin, buyer, seller, and rider access remains unchanged.
5. Do not apply migrations to production until the local Supabase migration suite and targeted regression tests pass.
6. Do not create paid Supabase branches or enable paid services without explicit cost approval.

## Monitoring

Use the Supabase notebook **QAMVIO Scale Watch** for read-only checks of:
- seller accounts, shops by approval state, products, orders, riders;
- PostgreSQL database size;
- largest tables, estimated live/dead tuples, sequential and index scans;
- daily order volume over 30 days;
- service log volume over 24 hours.

Check Supabase Billing for Storage, egress, Realtime and Edge Function usage separately. A database-size query is not a complete usage meter.

## Capacity test gates before onboarding 5,000 sellers

Run against an isolated staging environment with synthetic accounts and no real customer data:
- 5,000 seller identities and representative shop/product records;
- concurrent seller sign-in, dashboard reads, product updates, order notifications;
- buyer catalog/search and order placement while sellers are active;
- rider presence/location updates while Admin fleet view refreshes;
- RLS isolation checks for every role and cross-shop access;
- notification delivery, retry/backoff, and duplicate-event checks.

Suggested initial acceptance targets (to be validated against the hosting plan and real devices):
- common dashboard/catalog reads: p95 under 500 ms;
- writes and order state transitions: p95 under 1 s;
- application/API error rate below 1% during the agreed test window;
- no cross-tenant data leakage, duplicate rider assignment, duplicate OTP acceptance, or lost order state;
- no sustained database CPU, connection, storage, or egress saturation.

These are proposed engineering gates, not measured current performance or a promise that a free plan can support 5,000 sellers.

## Known Supabase advisor findings to address

- Four seller push-token RLS policies were re-evaluating `auth.uid()` per row. The proposed migration wraps it in `(select auth.uid())` without changing the ownership predicates.
- Seven foreign-key columns were reported without covering indexes. The proposed migration adds indexes for seller push tokens, chat authors, OTP buyer/rider references, rider live locations, and rider request reviewer/zone references.
- The advisor also reports multiple permissive SELECT policies on several tables. These require a separate access-matrix review; do not mechanically merge them.

## Release checklist

- [ ] Local migrations apply from an empty database.
- [ ] pgTAP security and workflow suite passes.
- [ ] Admin, Seller, Market and Rider analyze/tests pass.
- [ ] All four Android release builds and signing checks pass.
- [ ] Physical-device checks pass for location accuracy/freshness, OTP lifecycle, seller order notifications, and app update flow.
- [ ] Review Supabase Billing quotas and actual Storage/egress usage.
- [ ] Run and record the 5,000-seller staging load test.
- [ ] Only then review and approve production migration/deployment.
