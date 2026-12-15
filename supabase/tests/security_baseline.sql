-- Core RLS and public RPC security invariants.
-- Run with: supabase test db
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT extensions.plan(7);

SELECT extensions.ok(NOT EXISTS (
  SELECT 1
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public'
    AND c.relkind IN ('r', 'p')
    AND NOT c.relrowsecurity
), 'every public table has row-level security enabled');

SELECT extensions.ok(NOT EXISTS (
  SELECT 1
  FROM unnest(ARRAY[
    'user_roles','orders','order_items','order_status_history','riders',
    'deliveries','payments','wallet_transactions','rider_cash_settlements',
    'payouts','inventory_movements','refunds','admin_audit_logs',
    'platform_settings'
  ]) AS t(table_name)
  WHERE has_table_privilege('anon', format('public.%I', table_name), 'SELECT')
), 'anonymous users cannot directly read sensitive marketplace tables');

SELECT extensions.ok(
  NOT has_schema_privilege('anon', 'public', 'CREATE')
  AND NOT has_schema_privilege('authenticated', 'public', 'CREATE'),
  'client roles cannot create objects in the public schema'
);

SELECT extensions.ok(NOT EXISTS (
  SELECT 1
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname LIKE 'qm\_%' ESCAPE '\'
    AND (
      p.prosecdef
      OR p.proconfig IS NULL
      OR NOT (p.proconfig @> ARRAY['search_path=""'])
    )
), 'public qm RPC wrappers are invoker functions with a fixed empty search_path');

SELECT extensions.ok(NOT EXISTS (
  SELECT 1
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname LIKE 'qm\_%' ESCAPE '\'
    AND p.proname <> 'qm_normalize_phone'
    AND has_function_privilege('anon', p.oid, 'EXECUTE')
), 'anonymous users cannot execute protected public qm RPCs');

SELECT extensions.ok(EXISTS (
  SELECT 1
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'qm_is_admin'
    AND NOT p.prosecdef
    AND p.proconfig @> ARRAY['search_path=""']
), 'qm_is_admin is a fixed-search-path invoker wrapper');

SELECT extensions.ok((
  SELECT position('u.is_active' IN p.prosrc) > 0
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'has_role'
), 'private role helper rejects inactive users');

SELECT * FROM extensions.finish();
ROLLBACK;
