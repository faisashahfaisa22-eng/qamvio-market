ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS buyer_name text;

CREATE OR REPLACE FUNCTION qamvio_private.snapshot_order_buyer_name()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_buyer_name text;
BEGIN
  SELECT NULLIF(BTRIM(u.full_name), '')
    INTO v_buyer_name
  FROM public.users AS u
  WHERE u.id = NEW.buyer_id;

  NEW.buyer_name := COALESCE(v_buyer_name, 'مشتری');
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION qamvio_private.snapshot_order_buyer_name() FROM PUBLIC, anon, authenticated;

UPDATE public.orders AS o
SET buyer_name = COALESCE(
  (SELECT NULLIF(BTRIM(u.full_name), '')
   FROM public.users AS u
   WHERE u.id = o.buyer_id),
  'مشتری'
);

ALTER TABLE public.orders
  ALTER COLUMN buyer_name SET DEFAULT 'مشتری',
  ALTER COLUMN buyer_name SET NOT NULL;

DROP TRIGGER IF EXISTS trg_snapshot_order_buyer_name ON public.orders;
CREATE TRIGGER trg_snapshot_order_buyer_name
BEFORE INSERT ON public.orders
FOR EACH ROW
EXECUTE FUNCTION qamvio_private.snapshot_order_buyer_name();

GRANT SELECT (buyer_name) ON public.orders TO authenticated;
