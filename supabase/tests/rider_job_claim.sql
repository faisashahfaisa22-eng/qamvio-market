-- Structural and privilege tests for Rider job discovery and atomic claiming.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(12);

SELECT extensions.ok(
  to_regprocedure('public.qm_rider_available_jobs()') IS NOT NULL,
  'Rider available-jobs RPC exists'
);
SELECT extensions.ok(
  to_regprocedure('public.qm_rider_claim_job(uuid)') IS NOT NULL,
  'Rider claim-job RPC exists'
);
SELECT extensions.ok(
  has_function_privilege('authenticated','public.qm_rider_available_jobs()','EXECUTE')
  AND has_function_privilege('authenticated','public.qm_rider_claim_job(uuid)','EXECUTE'),
  'authenticated users can call Rider RPC wrappers'
);
SELECT extensions.ok(
  NOT has_function_privilege('anon','public.qm_rider_available_jobs()','EXECUTE')
  AND NOT has_function_privilege('anon','public.qm_rider_claim_job(uuid)','EXECUTE'),
  'anonymous users cannot call Rider RPC wrappers'
);
SELECT extensions.ok((
  SELECT prosecdef AND proconfig @> ARRAY['search_path=""']
  FROM pg_proc
  WHERE oid='qamvio_private.rider_available_jobs()'::regprocedure
), 'available-jobs implementation is definer with fixed empty search_path');
SELECT extensions.ok((
  SELECT prosecdef AND proconfig @> ARRAY['search_path=""']
  FROM pg_proc
  WHERE oid='qamvio_private.rider_claim_job(uuid)'::regprocedure
), 'claim implementation is definer with fixed empty search_path');
SELECT extensions.ok((
  SELECT NOT prosecdef AND proconfig @> ARRAY['search_path=""']
  FROM pg_proc
  WHERE oid='public.qm_rider_available_jobs()'::regprocedure
), 'available-jobs public wrapper is invoker with fixed empty search_path');
SELECT extensions.ok((
  SELECT NOT prosecdef AND proconfig @> ARRAY['search_path=""']
  FROM pg_proc
  WHERE oid='public.qm_rider_claim_job(uuid)'::regprocedure
), 'claim public wrapper is invoker with fixed empty search_path');
SELECT extensions.ok((
  SELECT position('active_user' IN p.prosrc)>0
     AND position('has_role' IN p.prosrc)>0
     AND position('zone_id' IN p.prosrc)>0
  FROM pg_proc p
  WHERE p.oid='qamvio_private.rider_available_jobs()'::regprocedure
), 'available jobs require an active rider and match the rider zone');
SELECT extensions.ok((
  SELECT position('rider_id IS NULL' IN p.prosrc)>0
     AND position('o.status = ''ready''' IN p.prosrc)>0
     AND position('is_available' IN p.prosrc)>0
  FROM pg_proc p
  WHERE p.oid='qamvio_private.rider_available_jobs()'::regprocedure
), 'available jobs are limited to unclaimed ready orders and online riders');
SELECT extensions.ok((
  SELECT position('FOR UPDATE' IN upper(p.prosrc))>0
     AND position('v_delivery.rider_id IS NOT NULL' IN p.prosrc)>0
     AND position('v_order.delivery_zone_id <> v_rider.zone_id' IN p.prosrc)>0
  FROM pg_proc p
  WHERE p.oid='qamvio_private.rider_claim_job(uuid)'::regprocedure
), 'claim locks rows and rejects claimed or out-of-zone orders');
SELECT extensions.ok((
  SELECT position('SET is_available = false' IN p.prosrc)>0
     AND position('v_order.total' IN p.prosrc)>0
  FROM pg_proc p
  WHERE p.oid='qamvio_private.rider_claim_job(uuid)'::regprocedure
), 'successful claim makes rider unavailable and snapshots COD amount');

SELECT * FROM extensions.finish();
ROLLBACK;
