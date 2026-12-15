# QAMVIO Market — Supabase migration history

Audit date: 2026-12-15 (UTC)

## Source of truth

The connected Supabase project's migration history is the source of truth for
what has been recorded as applied. The live database currently reports 18
applied migrations:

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

## Repository alignment completed

- The buyer-name migration filename now matches the exact applied remote version
  `20261215110644`. Its SQL was checked against the live column, default,
  trigger, trigger function, and column grants before the filename was changed.
- The unregistered `20261215130000_qamvio_admin_role_detection_rpc.sql` source
  was moved out of the active migrations directory to `supabase/archive/`.
  The live function already existed, but that version was absent from the
  remote migration history. Keeping it in the active migrations directory
  would cause a future push to reapply the SECURITY DEFINER definition.
- The verified replacement is recorded as
  `20261215145843_qm_is_admin_security_invoker.sql`.
- The three other recent migration files match their remote versions:
  `20261215100659`, `20261215100918`, and `20261215105324`.

## Historical source gap — not yet reconciled

The first 13 remote migrations (versions from `20261214055038` through
`20261214140218`) are not present as exact SQL migration files in the
repository. The GitHub history confirms that the active migrations directory
was added later and does not contain those original scripts.

The Library contains related files such as `qamvio_market_v3_1_patch.sql`,
`qamvio_market_step3_revised.sql`, and `qamvio_market_combined.sql`.
Those documents explicitly identify the combined package and Step 3 as
DRAFT / NOT EXECUTED and require the original V3 migration. They are not
authoritative replacements for the 13 applied remote migrations. In
particular, the original V3 and Step 4A–4H SQL sources were not recovered.

Do not create empty placeholder migrations, replay those draft scripts against
the live database, or manually insert/delete rows in
`supabase_migrations.schema_migrations`.

## Required recovery before database reset or further migration pushes

The 13 missing historical SQL sources must either be recovered exactly, or
the team must deliberately adopt a reviewed schema-baseline migration from
the current remote database. The latter requires the Supabase CLI workflow
(`supabase db pull` plus carefully reviewed migration-history repair) from a
linked local checkout. That workflow is not performed by this repository-only
audit. Until it is completed and verified, do not run `supabase db reset` or
`supabase db push` against this project.

The live database schema and data were not reset or recreated during this
audit.
