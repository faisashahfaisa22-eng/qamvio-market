
DROP POLICY IF EXISTS qm_public_read ON public.reviews;
DROP POLICY IF EXISTS qm_public_reviews_read ON public.reviews;

CREATE POLICY qm_public_read ON public.reviews
FOR SELECT TO anon,authenticated
USING (is_visible AND qamvio_private.public_shop(shop_id));
