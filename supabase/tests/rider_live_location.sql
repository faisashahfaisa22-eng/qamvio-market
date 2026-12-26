-- Catalog / privilege / source-level tests for live Rider location.
-- Run with: supabase test db
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(11);

SELECT extensions.ok(to_regclass('qamvio_private.rider_live_location') IS NOT NULL,
  'rider_live_location table exists');

SELECT extensions.ok((
  SELECT c.relrowsecurity FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'qamvio_private' AND c.relname = 'rider_live_location'
), 'RLS is enabled on rider_live_location');

SELECT extensions.ok((
  SELECT count(*) = 0 FROM pg_policies
  WHERE schemaname = 'qamvio_private' AND tablename = 'rider_live_location'
), 'rider_live_location has no RLS policies');

SELECT extensions.ok(
  NOT has_table_privilege('anon', 'qamvio_private.rider_live_location', 'SELECT,INSERT,UPDATE,DELETE')
  AND NOT has_table_privilege('authenticated', 'qamvio_private.rider_live_location', 'SELECT,INSERT,UPDATE,DELETE'),
  'anon and authenticated have no direct table privileges');

SELECT extensions.ok((
  SELECT count(*) = 3
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private'
    AND p.proname IN ('rider_report_location', 'buyer_get_rider_location', 'rider_live_location_cleanup')
    AND p.prosecdef
    AND p.proconfig @> ARRAY['search_path=""']
), 'location functions are SECURITY DEFINER with empty search_path');

SELECT extensions.ok((
  SELECT count(*) = 2
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname IN ('qm_rider_report_location', 'qm_buyer_get_rider_location')
    AND NOT p.prosecdef
), 'public location wrappers are SECURITY INVOKER');

SELECT extensions.ok(
  has_function_privilege('authenticated', 'public.qm_buyer_get_rider_location(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.qm_buyer_get_rider_location(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon',
    'public.qm_rider_report_location(uuid,double precision,double precision,double precision,double precision,double precision)', 'EXECUTE'),
  'anon cannot call location RPCs; authenticated can');

SELECT extensions.ok((
  SELECT position('IS DISTINCT FROM auth.uid()' IN p.prosrc) > 0
     AND position('''picked_up''' IN p.prosrc) > 0
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private' AND p.proname = 'rider_report_location'
), 'rider_report_location checks assignment (NULL-safe) and picked_up status');

SELECT extensions.ok((
  SELECT position('v_o.buyer_id IS DISTINCT FROM auth.uid()' IN p.prosrc) > 0
     AND position('''out_for_delivery''' IN p.prosrc) > 0
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'qamvio_private' AND p.proname = 'buyer_get_rider_location'
), 'buyer_get_rider_location is limited to the order owner and out_for_delivery');

SELECT extensions.ok(EXISTS (
  SELECT 1 FROM pg_trigger t
  WHERE t.tgrelid = 'public.deliveries'::regclass
    AND t.tgname = 'deliveries_rider_live_location_cleanup'
    AND NOT t.tgisinternal
), 'cleanup trigger exists on public.deliveries');

SELECT extensions.ok(
  NOT has_function_privilege('anon', 'public.qm_buyer_get_delivery_otp(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.qm_rider_claim_job(uuid)', 'EXECUTE'),
  'anonymous users cannot request delivery OTP or claim rider jobs');

SELECT * FROM extensions.finish();
ROLLBACK;
