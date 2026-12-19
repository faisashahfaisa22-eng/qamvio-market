BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT extensions.plan(7);

SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid='public.account_deletion_requests'::regclass),
  'account deletion requests has RLS enabled');

SELECT extensions.ok(
  EXISTS (SELECT 1 FROM pg_policies
          WHERE schemaname='public'
            AND tablename='account_deletion_requests'
            AND policyname='account_deletion_requests_deny_client_access'
            AND roles @> ARRAY['anon','authenticated']::name[]
            AND cmd='ALL'
            AND qual='false'
            AND with_check='false'),
  'explicit deny-all policy protects the private request queue');

SELECT extensions.ok(
  NOT has_table_privilege('anon','public.account_deletion_requests','SELECT'),
  'anon cannot select account deletion requests');

SELECT extensions.ok(
  NOT has_table_privilege('authenticated','public.account_deletion_requests','SELECT'),
  'authenticated cannot select account deletion requests');

SELECT extensions.ok(
  NOT has_table_privilege('authenticated','public.account_deletion_requests','INSERT'),
  'authenticated cannot insert account deletion requests directly');

SELECT extensions.ok(
  has_table_privilege('service_role','public.account_deletion_requests','SELECT')
  AND has_table_privilege('service_role','public.account_deletion_requests','INSERT')
  AND has_table_privilege('service_role','public.account_deletion_requests','UPDATE'),
  'service role retains server-side queue access');

SELECT extensions.ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid='public.account_deletion_requests'::regclass),
  'table remains protected by row-level security');

SELECT * FROM extensions.finish();
ROLLBACK;
