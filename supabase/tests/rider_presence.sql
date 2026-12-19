-- Structural and privilege tests for Rider presence and Admin visibility.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(14);

SELECT extensions.ok(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='riders' AND column_name='last_seen_at'
  ),
  'riders has a heartbeat timestamp'
);
SELECT extensions.ok(
  (SELECT column_default LIKE 'false%' FROM information_schema.columns
   WHERE table_schema='public' AND table_name='riders' AND column_name='is_available'),
  'new rider profiles default to offline'
);
SELECT extensions.ok(
  to_regprocedure('public.qm_rider_set_availability(boolean)') IS NOT NULL
  AND to_regprocedure('public.qm_rider_heartbeat()') IS NOT NULL
  AND to_regprocedure('public.qm_rider_get_presence()') IS NOT NULL,
  'Rider availability and heartbeat RPCs exist'
);
SELECT extensions.ok(
  to_regprocedure('public.qm_admin_rider_presence()') IS NOT NULL,
  'Admin rider presence RPC exists'
);
SELECT extensions.ok(
  has_function_privilege('authenticated','public.qm_rider_heartbeat()','EXECUTE')
  AND has_function_privilege('authenticated','public.qm_rider_set_availability(boolean)','EXECUTE')
  AND has_function_privilege('authenticated','public.qm_rider_get_presence()','EXECUTE')
  AND has_function_privilege('authenticated','public.qm_admin_rider_presence()','EXECUTE'),
  'authenticated users can call the guarded RPC wrappers'
);
SELECT extensions.ok(
  NOT has_function_privilege('anon','public.qm_rider_heartbeat()','EXECUTE')
  AND NOT has_function_privilege('anon','public.qm_rider_set_availability(boolean)','EXECUTE')
  AND NOT has_function_privilege('anon','public.qm_rider_get_presence()','EXECUTE')
  AND NOT has_function_privilege('anon','public.qm_admin_rider_presence()','EXECUTE'),
  'anonymous users cannot call presence RPCs'
);
SELECT extensions.ok((
  SELECT prosecdef AND proconfig @> ARRAY['search_path=""']
  FROM pg_proc WHERE oid='qamvio_private.rider_heartbeat()'::regprocedure
), 'heartbeat implementation is definer with fixed empty search_path');
SELECT extensions.ok((
  SELECT NOT prosecdef AND proconfig @> ARRAY['search_path=""']
  FROM pg_proc WHERE oid='public.qm_rider_heartbeat()'::regprocedure
), 'heartbeat wrapper is invoker with fixed empty search_path');
SELECT extensions.ok((
  SELECT position('last_seen_at' IN p.prosrc)>0
     AND position('active_user' IN p.prosrc)>0
     AND position('has_role' IN p.prosrc)>0
  FROM pg_proc p WHERE p.oid='qamvio_private.rider_heartbeat()'::regprocedure
), 'heartbeat only updates authenticated active riders');
SELECT extensions.ok((
  SELECT position('90 seconds' IN p.prosrc)>0
     AND position('last_seen_at' IN p.prosrc)>0
  FROM pg_proc p WHERE p.oid='qamvio_private.rider_available_jobs()'::regprocedure
), 'stale riders do not receive new delivery offers');
SELECT extensions.ok((
  SELECT position('90 seconds' IN p.prosrc)>0
     AND position('last_seen_at' IN p.prosrc)>0
  FROM pg_proc p WHERE p.oid='qamvio_private.rider_claim_job(uuid)'::regprocedure
), 'stale riders cannot claim a delivery');
SELECT extensions.ok((
  SELECT position('is_admin' IN p.prosrc)>0
  FROM pg_proc p WHERE p.oid='qamvio_private.admin_rider_presence()'::regprocedure
), 'Admin presence endpoint checks administrator permission');
SELECT extensions.ok((
  SELECT position('online' IN p.prosrc)>0
     AND position('offline' IN p.prosrc)>0
     AND position('busy' IN p.prosrc)>0
     AND position('last_seen_at' IN p.prosrc)>0
  FROM pg_proc p WHERE p.oid='qamvio_private.admin_rider_presence()'::regprocedure
), 'Admin endpoint separates online, offline and busy riders');
SELECT extensions.ok(
  EXISTS (SELECT 1 FROM pg_indexes
          WHERE schemaname='public' AND indexname='idx_riders_presence'),
  'rider presence index exists'
);

SELECT * FROM extensions.finish();
ROLLBACK;
