-- Structural and privilege regression tests for Rider OTP database RPCs.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(19);

SELECT extensions.ok(to_regclass('qamvio_private.delivery_otp_state') IS NOT NULL,
 'private OTP state table exists');
SELECT extensions.ok((SELECT relrowsecurity FROM pg_class WHERE oid='qamvio_private.delivery_otp_state'::regclass),
 'OTP state table has RLS enabled');
SELECT extensions.ok(NOT has_table_privilege('authenticated','qamvio_private.delivery_otp_state','SELECT'),
 'authenticated cannot read private OTP state');
SELECT extensions.ok(NOT has_table_privilege('anon','qamvio_private.delivery_otp_state','SELECT'),
 'anon cannot read private OTP state');

SELECT extensions.ok(has_schema_privilege('authenticated','qamvio_private','USAGE'),
 'authenticated retains schema usage for public invoker RPC wrappers');

SELECT extensions.ok(to_regprocedure('public.qm_buyer_get_delivery_otp(uuid)') IS NOT NULL,
 'Buyer OTP retrieval RPC exists');
SELECT extensions.ok(to_regprocedure('public.qm_buyer_regenerate_delivery_otp(uuid)') IS NOT NULL,
 'Buyer OTP regeneration RPC exists');
SELECT extensions.ok(to_regprocedure('public.qm_rider_complete_delivery(uuid,text,bigint,text,text)') IS NOT NULL,
 'Rider OTP completion RPC exists');
SELECT extensions.ok(to_regprocedure('public.qm_admin_reset_delivery_otp(uuid,text)') IS NOT NULL,
 'Admin OTP reset RPC exists');

SELECT extensions.ok(NOT has_function_privilege('anon','public.qm_buyer_get_delivery_otp(uuid)','EXECUTE'),
 'anon cannot retrieve Buyer OTP');
SELECT extensions.ok(NOT has_function_privilege('anon','public.qm_rider_complete_delivery(uuid,text,bigint,text,text)','EXECUTE'),
 'anon cannot complete delivery');
SELECT extensions.ok(NOT has_function_privilege('authenticated','qamvio_private.delivery_otp_code(uuid,bytea)','EXECUTE'),
 'clients cannot call OTP derivation helper');

SELECT extensions.ok((
 SELECT position('attempts >= 5' IN p.prosrc)>0
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='qamvio_private' AND p.proname='rider_complete_delivery'
), 'completion enforces five-attempt limit');
SELECT extensions.ok((
 SELECT position('interval ''12 hours''' IN p.prosrc)>0
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='qamvio_private' AND p.proname='buyer_get_delivery_otp'
), 'issued OTP expires after twelve hours');
SELECT extensions.ok((
 SELECT position('issue_count >= 4' IN p.prosrc)>0
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='qamvio_private' AND p.proname='buyer_regenerate_delivery_otp'
), 'OTP regeneration is bounded');

SELECT extensions.ok((
 SELECT position('attempts=0' IN p.prosrc)>0
    AND position('consumed_at=NULL' IN p.prosrc)>0
    AND position('v_new_cycle' IN p.prosrc)>0
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='qamvio_private' AND p.proname='buyer_regenerate_delivery_otp'
), 'new delivery cycle regeneration resets attempts and consumed state');

SELECT extensions.ok((
 SELECT position('RETURN CASE WHEN v_s.attempts+1 >= 5 THEN ''otp_locked'' ELSE ''otp_invalid'' END' IN p.prosrc)>0
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='qamvio_private' AND p.proname='rider_complete_delivery'
), 'malformed OTP attempts return locked on the fifth failure');
SELECT extensions.ok((
 SELECT position('consumed_at=coalesce(consumed_at,now())' IN p.prosrc)>0
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='qamvio_private' AND p.proname='invalidate_delivery_otp'
), 'delivery state changes invalidate active OTP');

SELECT extensions.ok(NOT has_function_privilege('anon','public.qm_admin_reset_delivery_otp(uuid,text)','EXECUTE'),
 'anon cannot invoke Admin OTP reset');
SELECT * FROM extensions.finish();
ROLLBACK;
