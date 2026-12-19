-- Regression tests for fail-closed legacy Rider delivery completion.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(8);

SELECT extensions.ok(to_regprocedure('qamvio_private.rider_update_delivery(uuid,text,bigint,text,text)') IS NOT NULL,
  'private legacy Rider update function exists');

SELECT extensions.ok((
  SELECT p.prosecdef AND p.proconfig @> ARRAY['search_path=""']
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='qamvio_private' AND p.proname='rider_update_delivery'
), 'legacy Rider update is SECURITY DEFINER with empty search_path');

SELECT extensions.ok((
  SELECT position('p_new_status = ''delivered''' IN p.prosrc) > 0
     AND position('OTP verification is required' IN p.prosrc) > 0
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='qamvio_private' AND p.proname='rider_update_delivery'
), 'legacy delivery completion is explicitly rejected pending OTP RPC');

SELECT extensions.ok((
  SELECT position('IS DISTINCT FROM auth.uid()' IN p.prosrc) > 0
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='qamvio_private' AND p.proname='rider_update_delivery'
), 'rider ownership comparison is NULL-safe');

SELECT extensions.ok(
  has_function_privilege('authenticated',
    'public.qm_rider_update_delivery(uuid,text,bigint,text,text)','EXECUTE'),
  'authenticated retains the public Rider workflow wrapper');

SELECT extensions.ok(
  NOT has_function_privilege('anon',
    'public.qm_rider_update_delivery(uuid,text,bigint,text,text)','EXECUTE'),
  'anon cannot execute the public Rider workflow wrapper');

SELECT extensions.ok(
  has_function_privilege('authenticated',
    'qamvio_private.rider_update_delivery(uuid,text,bigint,text,text)','EXECUTE'),
  'authenticated can invoke the private implementation only through its internal authorization checks');

SELECT extensions.ok(
  NOT has_function_privilege('anon',
    'qamvio_private.rider_update_delivery(uuid,text,bigint,text,text)','EXECUTE'),
  'anon cannot call the private implementation');

SELECT * FROM extensions.finish();
ROLLBACK;
