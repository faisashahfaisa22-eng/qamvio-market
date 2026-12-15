
CREATE OR REPLACE FUNCTION qamvio_private.rider_submit_cash_settlement(
  p_cash_handed_over bigint,
  p_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_expected bigint;
  v_settlement_id uuid;
  v_settlement_date date := (now() AT TIME ZONE 'Asia/Kabul')::date;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;
  IF p_cash_handed_over IS NULL OR p_cash_handed_over<0 THEN
    RAISE EXCEPTION 'Cash handed over cannot be negative';
  END IF;

  PERFORM 1 FROM public.riders WHERE user_id=auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Rider profile not found'; END IF;

  PERFORM 1 FROM public.deliveries
  WHERE rider_id=auth.uid() AND status='delivered' AND settlement_id IS NULL
  FOR UPDATE;

  SELECT coalesce(sum(cod_collected),0)::bigint INTO v_expected
  FROM public.deliveries
  WHERE rider_id=auth.uid() AND status='delivered' AND settlement_id IS NULL;

  IF v_expected<=0 THEN RAISE EXCEPTION 'No unsettled COD collections were found'; END IF;

  -- difference is a generated column; PostgreSQL calculates it from the two cash values.
  INSERT INTO public.rider_cash_settlements(
    rider_id,settlement_date,expected_cash,cash_handed_over,status,note
  )
  VALUES (
    auth.uid(),v_settlement_date,v_expected,p_cash_handed_over,
    'submitted',nullif(btrim(p_note),'')
  )
  RETURNING id INTO v_settlement_id;

  UPDATE public.deliveries
  SET settlement_id=v_settlement_id
  WHERE rider_id=auth.uid() AND status='delivered' AND settlement_id IS NULL;

  RETURN v_settlement_id;
END;
$$;
