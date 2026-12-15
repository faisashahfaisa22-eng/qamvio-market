CREATE OR REPLACE FUNCTION public.qm_is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT qamvio_private.is_admin();
$function$;

REVOKE ALL ON FUNCTION public.qm_is_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.qm_is_admin() TO authenticated;
