
-- QAMVIO MARKET and SELLER both require a verified signed-in account.
-- Remove anonymous catalog access; authenticated reads remain protected by the
-- existing owner/public-listing RLS policies.
REVOKE SELECT ON TABLE
  public.categories,
  public.delivery_zones,
  public.shops,
  public.products,
  public.product_images
FROM anon;
