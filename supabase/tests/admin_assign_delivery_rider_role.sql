-- Regression tests for the admin-to-rider assignment authorization check.
-- Run with: supabase test db
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT extensions.plan(7);

SELECT extensions.ok(EXISTS (
  SELECT 1
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'admin_assign_delivery'
    AND pg_get_function_identity_arguments(p.oid) = 'p_order_id uuid, p_rider_id uuid'
), 'admin_assign_delivery exists');

SELECT extensions.ok((
  SELECT p.prosecdef
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'admin_assign_delivery'
), 'admin_assign_delivery remains SECURITY DEFINER');

SELECT extensions.ok((
  SELECT p.proconfig @> ARRAY['search_path=""']
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'admin_assign_delivery'
), 'admin_assign_delivery pins an empty search_path');

SELECT extensions.ok((
  SELECT position('u.id = p_rider_id' IN p.prosrc) > 0
     AND position('ur.role = ''rider''' IN p.prosrc) > 0
     AND position('u.is_active' IN p.prosrc) > 0
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'admin_assign_delivery'
), 'function validates the target active rider account and role');

SELECT extensions.ok((
  SELECT position('qamvio_private.has_role(''rider'')' IN p.prosrc) = 0
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'admin_assign_delivery'
), 'function does not test the Admin caller as the rider');

SELECT extensions.ok(
  has_function_privilege(
    'authenticated',
    'public.qm_admin_assign_delivery(uuid,uuid)',
    'EXECUTE'
  ),
  'authenticated can execute the public Admin RPC'
);

SELECT extensions.ok(
  NOT has_function_privilege(
    'anon',
    'public.qm_admin_assign_delivery(uuid,uuid)',
    'EXECUTE'
  ),
  'anon cannot execute the public Admin RPC'
);

SELECT * FROM extensions.finish();
ROLLBACK;
