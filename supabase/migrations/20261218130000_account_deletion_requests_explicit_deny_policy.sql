-- Explicitly document that account deletion requests are server-only.
-- No anon/authenticated policies are intentionally provided; service_role
-- bypasses RLS and retains the grants from the original migration.
DROP POLICY IF EXISTS account_deletion_requests_deny_client_access
  ON public.account_deletion_requests;

CREATE POLICY account_deletion_requests_deny_client_access
  ON public.account_deletion_requests
  AS RESTRICTIVE
  FOR ALL
  TO anon, authenticated
  USING (false)
  WITH CHECK (false);

REVOKE ALL ON TABLE public.account_deletion_requests FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.account_deletion_requests TO service_role;
