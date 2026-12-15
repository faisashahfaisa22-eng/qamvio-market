
CREATE UNIQUE INDEX IF NOT EXISTS reviews_one_per_order_uidx
ON public.reviews(order_id);

DROP POLICY IF EXISTS qm_buyer_insert ON public.reviews;

CREATE OR REPLACE FUNCTION qamvio_private.buyer_submit_review(
  p_order_id uuid,
  p_rating integer,
  p_comment text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_review_id uuid;
  v_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;
  IF p_rating IS NULL OR p_rating<1 OR p_rating>5 THEN
    RAISE EXCEPTION 'Review rating must be between 1 and 5';
  END IF;
  IF p_comment IS NOT NULL AND length(btrim(p_comment))>2000 THEN
    RAISE EXCEPTION 'Review comment cannot exceed 2000 characters';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id=p_order_id AND buyer_id=auth.uid()
  FOR UPDATE;
  IF NOT FOUND OR v_order.status<>'delivered' THEN
    RAISE EXCEPTION 'Only your delivered orders can be reviewed';
  END IF;

  INSERT INTO public.reviews(order_id,buyer_id,shop_id,rating,comment)
  VALUES (v_order.id,auth.uid(),v_order.shop_id,p_rating,nullif(btrim(p_comment),''))
  RETURNING id INTO v_review_id;

  SELECT owner_id INTO v_owner FROM public.shops WHERE id=v_order.shop_id;
  INSERT INTO public.notifications(user_id,title,body)
  VALUES (v_owner,'New customer review','A customer left a review for order '||v_order.order_no||'.');

  RETURN v_review_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.buyer_submit_review(uuid,integer,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.buyer_submit_review(uuid,integer,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_buyer_submit_review(
  p_order_id uuid,
  p_rating integer,
  p_comment text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.buyer_submit_review(p_order_id,p_rating,p_comment);
$$;
REVOKE ALL ON FUNCTION public.qm_buyer_submit_review(uuid,integer,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_buyer_submit_review(uuid,integer,text) TO authenticated;
