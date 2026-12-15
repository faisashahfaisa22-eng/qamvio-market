-- Regression test for the admin-to-rider assignment authorization check.
-- Run with: supabase test db
DO $test$
DECLARE
  v_source text;
  v_is_security_definer boolean;
  v_config text[];
  v_oid oid;
BEGIN
  SELECT p.oid, p.prosrc, p.prosecdef, p.proconfig
  INTO v_oid, v_source, v_is_security_definer, v_config
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname = 'admin_assign_delivery'
    AND pg_get_function_identity_arguments(p.oid) = 'p_order_id uuid, p_rider_id uuid';

  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'admin_assign_delivery function is missing';
  END IF;

  IF NOT v_is_security_definer THEN
    RAISE EXCEPTION 'admin_assign_delivery must remain SECURITY DEFINER';
  END IF;

  IF v_config IS NULL OR NOT (v_config @> ARRAY['search_path=""']) THEN
    RAISE EXCEPTION 'admin_assign_delivery must pin an empty search_path';
  END IF;

  IF position('ur.user_id = p_rider_id' IN v_source) = 0
     OR position('ur.role = ''rider''' IN v_source) = 0
     OR position('u.is_active' IN v_source) = 0 THEN
    RAISE EXCEPTION 'admin_assign_delivery must validate the target rider role and active user';
  END IF;

  IF position('qamvio_private.has_role(''rider'')' IN v_source) > 0 THEN
    RAISE EXCEPTION 'admin_assign_delivery must not test the admin caller as the rider';
  END IF;

  IF NOT has_function_privilege(
    'authenticated',
    'public.qm_admin_assign_delivery(uuid,uuid)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'authenticated must retain access to the public admin assignment RPC';
  END IF;

  IF has_function_privilege(
    'anon',
    'public.qm_admin_assign_delivery(uuid,uuid)',
    'EXECUTE'
  ) THEN
    RAISE EXCEPTION 'anon must not execute the admin assignment RPC';
  END IF;
END
$test$;
