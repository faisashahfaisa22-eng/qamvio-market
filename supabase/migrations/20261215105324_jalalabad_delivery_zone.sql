-- QAMVIO: activate Jalalabad city delivery and charge AFN 10 only for each kg
-- after the first kg, which is included in the base AFN 50 delivery fee.

DO $migration$
DECLARE
  v_definition text;
  v_old text := 'v_delivery_fee := v_zone.base_fee + (v_zone.per_kg_fee * ceil(v_total_weight))::bigint;';
  v_new text := 'v_delivery_fee := v_zone.base_fee + (v_zone.per_kg_fee * greatest(ceil(v_total_weight) - 1, 0))::bigint;';
BEGIN
  v_definition := pg_get_functiondef(
    'qamvio_private.place_order(uuid,uuid,jsonb,text)'::regprocedure
  );

  IF position(v_new in v_definition) > 0 THEN
    NULL; -- The live database may already contain this change.
  ELSIF length(v_definition) - length(replace(v_definition, v_old, '')) = length(v_old) THEN
    EXECUTE replace(v_definition, v_old, v_new);
  ELSE
    RAISE EXCEPTION 'Unexpected delivery-fee formula in qamvio_private.place_order';
  END IF;
END
$migration$;

INSERT INTO public.delivery_zones
  (name, province, district, base_fee, per_kg_fee, free_above, min_order, is_active)
VALUES
  ('Jalalabad City', 'Nangarhar', 'Jalalabad', 50, 10, 2000, 200, true)
ON CONFLICT (province, district) DO UPDATE
SET name = EXCLUDED.name,
    base_fee = EXCLUDED.base_fee,
    per_kg_fee = EXCLUDED.per_kg_fee,
    free_above = EXCLUDED.free_above,
    min_order = EXCLUDED.min_order,
    is_active = true;
