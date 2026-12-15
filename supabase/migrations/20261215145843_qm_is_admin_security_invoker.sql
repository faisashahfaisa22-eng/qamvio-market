-- The exposed wrapper must run as the caller. The private helper performs
-- the narrowly scoped role lookup as its trusted owner and checks auth.uid().
CREATE OR REPLACE FUNCTION public.qm_is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path TO ''
AS $function$
  SELECT qamvio_private.is_admin();
$function$;

REVOKE ALL ON FUNCTION public.qm_is_admin() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_is_admin() TO authenticated;
