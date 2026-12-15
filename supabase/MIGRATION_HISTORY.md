# QAMVIO Market — Supabase migration history

Audit date: 2026-12-15 (UTC)

## Source of truth and reconciliation status

The connected Supabase project's `supabase_migrations.schema_migrations` table
is the source of truth for what has been recorded as applied. It contains 19
migration versions. The exact SQL text for each applied migration is retained
in its `statements[1]` entry.

All 19 remote migration versions are represented in the repository. Seventeen
historical migration files and the new rider-assignment migration match their
remote ledger statements byte-for-byte. The first migration's original remote
SQL is preserved byte-for-byte in
`supabase/archive/20261214055038_secure_rls_auto_enable_and_public_defaults.remote.sql`.
Its active local-replay file has a documented conditional guard, described
below, because the original remote baseline depended on a pre-existing event
trigger function that is not created by the migration history.

| Version (UTC) | Migration |
| --- | --- |
| 20261214055038 | secure_rls_auto_enable_and_public_defaults |
| 20261214060710 | qamvio_market_phase1_migration_v3 |
| 20261214060812 | qamvio_market_v3_1_integrity_privilege_patch |
| 20261214061058 | qamvio_market_step3_revised_private_policy_helpers |
| 20261214061208 | qamvio_market_phase1_foreign_key_indexes |
| 20261214133632 | qamvio_market_step4a_auth_roles_storage |
| 20261214134131 | qamvio_market_step4b_order_delivery_finance |
| 20261214134931 | qamvio_market_step4c_workflow_hardening |
| 20261214135206 | qamvio_market_step4d_settlement_generated_difference_fix |
| 20261214135542 | qamvio_market_step4e_secure_buyer_reviews |
| 20261214135634 | qamvio_market_step4f_review_visibility_rls_fix |
| 20261214135828 | qamvio_market_step4g_remove_duplicate_review_index |
| 20261214140218 | qamvio_market_step4h_admin_read_endpoints |
| 20261215100659 | qamvio_mobile_client_column_grants |
| 20261215100918 | qamvio_auth_only_catalog_reads |
| 20261215105324 | jalalabad_delivery_zone |
| 20261215110644 | seller_order_buyer_name_only |
| 20261215145843 | qm_is_admin_security_invoker |
| 20261215182831 | qamvio_fix_admin_assign_delivery_rider_role |

## Recovery and hardening details

- The original SQL for the first 13 migrations was recovered directly from the
  already-applied Supabase migration ledger, not reconstructed from drafts.
- The three recent migration files `20261215100659`,
  `20261215100918`, and `20261215105324` were corrected to match their
  recorded SQL exactly.
- The buyer-name migration filename now matches the applied remote version
  `20261215110644`, and its SQL matches the ledger exactly.
- The unregistered `20261215130000_qamvio_admin_role_detection_rpc.sql`
  source was moved out of the active migrations directory to
  `supabase/archive/`. That older definition used `SECURITY DEFINER` and
  was not recorded as an applied migration. Keeping it active could reintroduce
  the Admin Security Advisor finding on a future push.
- The verified replacement is recorded as
  `20261215145843_qm_is_admin_security_invoker.sql`.
- Migration `20261215182831` fixes rider assignment: the Admin RPC now checks
  that the target rider has an active user record and a `rider` role, rather
  than incorrectly checking whether the Admin caller has the rider role.
- The original remote SQL for migration `20261214055038` unconditionally
  revokes privileges from `public.rls_auto_enable()`. On the connected
  production database, this function belongs to the pre-existing
  `ensure_rls` DDL event trigger, but the function is not created by any
  recorded migration. A clean local database therefore failed at migration 1.
- The active local-replay migration now checks
  `to_regprocedure('public.rls_auto_enable()')` before issuing the revoke.
  On the existing remote database the migration is already applied and is not
  replayed. On a fresh database the absent function is safely skipped. The
  exact original remote statement remains archived for audit.
- Migrations `20261214060710` and `20261214061058` explicitly enable RLS
  on all 23 application tables, so clean local replay does not depend on the
  remote-only event trigger for those tables.
- pgTAP regression tests are stored in
  `supabase/tests/admin_assign_delivery_rider_role.sql` and
  `supabase/tests/security_baseline.sql`.

## Verification

- The rider-assignment fix was first tested inside a transaction that was
  rolled back, then applied as the new migration.
- The deployed function passed a second transaction-scoped Admin/Rider test:
  assignment succeeded, the COD amount matched the order total, the rider saw
  the assigned delivery, and the rider could not mark themselves available
  while that delivery remained active.
- A 12-check transaction-scoped Buyer/Seller/Admin/Rider workflow test passed:
  Buyer order creation and stock reservation; cross-Buyer and cross-Seller
  isolation; Seller status transitions; Admin rider assignment; Rider pickup;
  rejection of incorrect COD; exact-COD delivery completion; review and refund;
  Seller payout; and Admin dashboard access.
- Two additional review-visibility checks passed: a visible review was readable
  by an anonymous visitor, and a hidden review was no longer publicly visible.
- Three role-escalation checks passed: Buyer could not grant itself the Admin
  role, Seller could not approve a shop through an Admin RPC, and Admin retained
  dashboard access.
- Seven pgTAP assertions for rider assignment and seven security-baseline
  assertions passed against the connected database inside rolled-back
  transactions.
- The conditional first-migration guard was also executed against the
  connected remote baseline inside a rolled-back transaction.
- All synthetic workflow records and temporary Auth verification changes were
  rolled back. No test data was retained in production.
- The new rider-assignment migration source and archived original migration
  source match their respective live ledger statements byte-for-byte.

## Safety and deployment notes

- No historical migration was replayed against the live database during the
  original recovery; the SQL was read from the ledger and restored to GitHub.
- No production table data was reset or recreated.
- Do not manually insert or delete rows in
  `supabase_migrations.schema_migrations`.
- Before a future `supabase db push` or `supabase db reset`, run the
  Supabase CLI migration list from a linked local checkout and confirm it
  reports all 19 versions as aligned. This environment did not run the CLI.
