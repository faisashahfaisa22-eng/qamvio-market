
-- QAMVIO MARKET STEP 4A: Auth profiles, roles, admin controls, storage.
-- This migration is intentionally isolated to the Market project.

ALTER TABLE public.reviews
  ADD COLUMN IF NOT EXISTS is_visible boolean NOT NULL DEFAULT true;

CREATE OR REPLACE FUNCTION qamvio_private.normalize_phone_e164(p_phone text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_digits text;
  v_phone text;
BEGIN
  IF p_phone IS NULL OR btrim(p_phone) = '' THEN
    RAISE EXCEPTION 'Phone number is required';
  END IF;

  v_digits := regexp_replace(p_phone, '[^0-9]', '', 'g');

  IF left(btrim(p_phone), 1) = '+' THEN
    v_phone := '+' || v_digits;
  ELSIF left(v_digits, 2) = '00' THEN
    v_phone := '+' || substr(v_digits, 3);
  ELSIF left(v_digits, 2) = '93' THEN
    v_phone := '+' || v_digits;
  ELSE
    IF left(v_digits, 1) = '0' THEN
      v_digits := substr(v_digits, 2);
    END IF;
    v_phone := '+93' || v_digits;
  END IF;

  IF v_phone !~ '^\+[1-9][0-9]{1,14}$' THEN
    RAISE EXCEPTION 'Invalid phone number. Use a valid international number or an Afghanistan local number';
  END IF;

  RETURN v_phone;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.normalize_phone_e164(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.normalize_phone_e164(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.qm_normalize_phone(p_phone text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.normalize_phone_e164(p_phone);
$$;
REVOKE ALL ON FUNCTION public.qm_normalize_phone(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_normalize_phone(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.handle_auth_user_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_name text;
  v_language text;
  v_phone text;
BEGIN
  v_name := coalesce(nullif(btrim(NEW.raw_user_meta_data ->> 'full_name'), ''), '');
  v_language := CASE lower(coalesce(NEW.raw_user_meta_data ->> 'language', 'ps'))
    WHEN 'en' THEN 'en'
    WHEN 'ps' THEN 'ps'
    WHEN 'fa' THEN 'fa'
    WHEN 'ur' THEN 'ur'
    ELSE 'ps'
  END;

  v_phone := NULL;
  IF NEW.phone IS NOT NULL AND NEW.phone_confirmed_at IS NOT NULL THEN
    v_phone := qamvio_private.normalize_phone_e164(NEW.phone);
  END IF;

  INSERT INTO public.users(id, full_name, phone, language)
  VALUES (NEW.id, v_name, v_phone, v_language)
  ON CONFLICT (id) DO NOTHING;

  -- New accounts receive buyer only. Never trust user_metadata for roles.
  INSERT INTO public.user_roles(user_id, role)
  VALUES (NEW.id, 'buyer')
  ON CONFLICT (user_id, role) DO NOTHING;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.handle_auth_user_created() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.sync_verified_auth_phone()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_phone text;
BEGIN
  v_phone := NULL;
  IF NEW.phone IS NOT NULL AND NEW.phone_confirmed_at IS NOT NULL THEN
    v_phone := qamvio_private.normalize_phone_e164(NEW.phone);
  END IF;

  INSERT INTO public.users(id, phone)
  VALUES (NEW.id, v_phone)
  ON CONFLICT (id) DO UPDATE SET phone = EXCLUDED.phone;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.sync_verified_auth_phone() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS qm_auth_user_created ON auth.users;
CREATE TRIGGER qm_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION qamvio_private.handle_auth_user_created();

DROP TRIGGER IF EXISTS qm_auth_phone_sync ON auth.users;
CREATE TRIGGER qm_auth_phone_sync
AFTER UPDATE OF phone, phone_confirmed_at ON auth.users
FOR EACH ROW
WHEN (OLD.phone IS DISTINCT FROM NEW.phone OR OLD.phone_confirmed_at IS DISTINCT FROM NEW.phone_confirmed_at)
EXECUTE FUNCTION qamvio_private.sync_verified_auth_phone();

CREATE OR REPLACE FUNCTION qamvio_private.write_admin_audit(
  p_action text,
  p_entity_table text,
  p_entity_id uuid,
  p_old_data jsonb,
  p_new_data jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;

  INSERT INTO public.admin_audit_logs(
    actor_id, action, entity_table, entity_id, old_data, new_data
  )
  VALUES (
    auth.uid(), p_action, p_entity_table, p_entity_id, p_old_data, p_new_data
  );
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.write_admin_audit(text,text,uuid,jsonb,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.write_admin_audit(text,text,uuid,jsonb,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.request_seller_role()
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_email_verified timestamptz;
  v_phone_verified timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() THEN
    RAISE EXCEPTION 'Active authenticated account required';
  END IF;

  SELECT email_confirmed_at, phone_confirmed_at
  INTO v_email_verified, v_phone_verified
  FROM auth.users
  WHERE id = auth.uid();

  IF v_email_verified IS NULL AND v_phone_verified IS NULL THEN
    RAISE EXCEPTION 'Verify your email address or phone number before requesting seller access';
  END IF;

  INSERT INTO public.user_roles(user_id, role)
  VALUES (auth.uid(), 'seller')
  ON CONFLICT (user_id, role) DO NOTHING;

  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.request_seller_role() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.request_seller_role() TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_request_seller_role()
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.request_seller_role();
$$;
REVOKE ALL ON FUNCTION public.qm_request_seller_role() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_request_seller_role() TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_set_user_role(
  p_user_id uuid,
  p_role text,
  p_enabled boolean
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old boolean;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF p_role NOT IN ('buyer','seller','rider','admin') THEN
    RAISE EXCEPTION 'Unsupported role';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id=p_user_id FOR UPDATE) THEN
    RAISE EXCEPTION 'User not found';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.user_roles WHERE user_id=p_user_id AND role=p_role
  ) INTO v_old;

  IF p_enabled THEN
    INSERT INTO public.user_roles(user_id,role)
    VALUES (p_user_id,p_role)
    ON CONFLICT (user_id,role) DO NOTHING;
  ELSE
    IF p_role='admin' AND v_old AND
       (SELECT count(*) FROM public.user_roles WHERE role='admin') <= 1 THEN
      RAISE EXCEPTION 'Cannot remove the last administrator';
    END IF;

    IF p_role='rider' AND EXISTS (
      SELECT 1 FROM public.deliveries
      WHERE rider_id=p_user_id AND status IN ('assigned','picked_up')
    ) THEN
      RAISE EXCEPTION 'Reassign active deliveries before removing rider access';
    END IF;

    DELETE FROM public.user_roles WHERE user_id=p_user_id AND role=p_role;
  END IF;

  PERFORM qamvio_private.write_admin_audit(
    CASE WHEN p_enabled THEN 'role_enabled' ELSE 'role_disabled' END,
    'user_roles',
    p_user_id,
    jsonb_build_object('role',p_role,'enabled',v_old),
    jsonb_build_object('role',p_role,'enabled',p_enabled)
  );
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_set_user_role(uuid,text,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_set_user_role(uuid,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_set_user_role(
  p_user_id uuid,
  p_role text,
  p_enabled boolean
)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_set_user_role(p_user_id,p_role,p_enabled);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_set_user_role(uuid,text,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_set_user_role(uuid,text,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_assign_rider(
  p_user_id uuid,
  p_zone_id uuid,
  p_vehicle_type text DEFAULT NULL,
  p_vehicle_no text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
  v_phone_verified timestamptz;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id=p_user_id AND is_active FOR UPDATE) THEN
    RAISE EXCEPTION 'Active user not found';
  END IF;

  SELECT phone_confirmed_at INTO v_phone_verified
  FROM auth.users WHERE id=p_user_id;
  IF v_phone_verified IS NULL THEN
    RAISE EXCEPTION 'Rider must verify a phone number before activation';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.delivery_zones WHERE id=p_zone_id AND is_active) THEN
    RAISE EXCEPTION 'Active delivery zone not found';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.deliveries
    WHERE rider_id=p_user_id AND status IN ('assigned','picked_up')
  ) AND EXISTS (
    SELECT 1 FROM public.riders WHERE user_id=p_user_id AND zone_id<>p_zone_id
  ) THEN
    RAISE EXCEPTION 'Cannot change rider zone while active deliveries are assigned';
  END IF;

  SELECT to_jsonb(r) INTO v_old FROM public.riders r WHERE r.user_id=p_user_id;

  INSERT INTO public.user_roles(user_id,role)
  VALUES (p_user_id,'rider')
  ON CONFLICT (user_id,role) DO NOTHING;

  INSERT INTO public.riders(user_id,vehicle_type,vehicle_no,zone_id,is_available)
  VALUES (p_user_id,p_vehicle_type,p_vehicle_no,p_zone_id,true)
  ON CONFLICT (user_id) DO UPDATE
    SET vehicle_type=EXCLUDED.vehicle_type,
        vehicle_no=EXCLUDED.vehicle_no,
        zone_id=EXCLUDED.zone_id;

  SELECT to_jsonb(r) INTO v_new FROM public.riders r WHERE r.user_id=p_user_id;
  PERFORM qamvio_private.write_admin_audit('rider_assigned','riders',p_user_id,v_old,v_new);

  RETURN p_user_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_assign_rider(uuid,uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_assign_rider(uuid,uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_assign_rider(
  p_user_id uuid,
  p_zone_id uuid,
  p_vehicle_type text DEFAULT NULL,
  p_vehicle_no text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_assign_rider(p_user_id,p_zone_id,p_vehicle_type,p_vehicle_no);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_assign_rider(uuid,uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_assign_rider(uuid,uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_deactivate_user(p_user_id uuid, p_is_active boolean)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;

  SELECT to_jsonb(u) INTO v_old FROM public.users u WHERE u.id=p_user_id FOR UPDATE;
  IF v_old IS NULL THEN
    RAISE EXCEPTION 'User not found';
  END IF;

  IF NOT p_is_active AND EXISTS (
    SELECT 1 FROM public.user_roles WHERE user_id=p_user_id AND role='admin'
  ) AND (SELECT count(*) FROM public.user_roles WHERE role='admin') <= 1 THEN
    RAISE EXCEPTION 'Cannot deactivate the last administrator';
  END IF;

  IF NOT p_is_active AND EXISTS (
    SELECT 1 FROM public.deliveries WHERE rider_id=p_user_id AND status IN ('assigned','picked_up')
  ) THEN
    RAISE EXCEPTION 'Reassign active deliveries before deactivating this rider';
  END IF;

  UPDATE public.users SET is_active=p_is_active WHERE id=p_user_id;

  PERFORM qamvio_private.write_admin_audit(
    CASE WHEN p_is_active THEN 'user_reactivated' ELSE 'user_deactivated' END,
    'users',p_user_id,v_old,
    jsonb_build_object('id',p_user_id,'is_active',p_is_active)
  );
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_deactivate_user(uuid,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_deactivate_user(uuid,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_deactivate_user(p_user_id uuid, p_is_active boolean)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_deactivate_user(p_user_id,p_is_active);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_deactivate_user(uuid,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_deactivate_user(uuid,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_approve_shop(
  p_shop_id uuid,
  p_status text,
  p_commission_pct numeric DEFAULT NULL,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
  v_owner uuid;
  v_pct numeric;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF p_status NOT IN ('approved','suspended') THEN
    RAISE EXCEPTION 'Shop status must be approved or suspended';
  END IF;
  SELECT to_jsonb(s),s.owner_id,s.commission_pct
  INTO v_old,v_owner,v_pct
  FROM public.shops s WHERE s.id=p_shop_id FOR UPDATE;
  IF v_old IS NULL THEN
    RAISE EXCEPTION 'Shop not found';
  END IF;

  IF p_commission_pct IS NOT NULL THEN
    v_pct := p_commission_pct;
  ELSIF p_status='approved' THEN
    SELECT coalesce((value #>> '{}')::numeric,0)
    INTO v_pct FROM public.platform_settings WHERE key='default_commission_pct';
    v_pct := coalesce(v_pct,0);
  END IF;

  IF v_pct < 0 OR v_pct > 100 THEN
    RAISE EXCEPTION 'Commission percentage must be between 0 and 100';
  END IF;

  UPDATE public.shops
  SET status=p_status,
      commission_pct=v_pct,
      approved_by=CASE WHEN p_status='approved' THEN auth.uid() ELSE approved_by END,
      approved_at=CASE WHEN p_status='approved' THEN coalesce(approved_at,now()) ELSE approved_at END
  WHERE id=p_shop_id;

  SELECT to_jsonb(s) INTO v_new FROM public.shops s WHERE s.id=p_shop_id;
  PERFORM qamvio_private.write_admin_audit('shop_'||p_status,'shops',p_shop_id,v_old,v_new);

  INSERT INTO public.notifications(user_id,title,body)
  VALUES (
    v_owner,
    CASE WHEN p_status='approved' THEN 'Shop approved' ELSE 'Shop suspended' END,
    coalesce(nullif(p_note,''),CASE WHEN p_status='approved' THEN 'Your shop is now approved.' ELSE 'Your shop has been suspended. Contact support for details.' END)
  );

  RETURN p_status;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_approve_shop(uuid,text,numeric,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_approve_shop(uuid,text,numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_approve_shop(
  p_shop_id uuid,
  p_status text,
  p_commission_pct numeric DEFAULT NULL,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_approve_shop(p_shop_id,p_status,p_commission_pct,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_approve_shop(uuid,text,numeric,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_approve_shop(uuid,text,numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.record_stock_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delta numeric(14,3);
  v_type text;
  v_order_id uuid;
  v_note text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_delta := NEW.stock_qty;
  ELSE
    v_delta := NEW.stock_qty - OLD.stock_qty;
  END IF;

  IF v_delta = 0 THEN
    RETURN NEW;
  END IF;

  v_type := coalesce(nullif(current_setting('app.movement_type', true), ''), 'adjustment');
  IF v_type NOT IN ('restock','sale','return','adjustment','cancel_restock') THEN
    RAISE EXCEPTION 'Invalid inventory movement type: %', v_type;
  END IF;

  v_order_id := nullif(current_setting('app.order_id', true), '')::uuid;
  v_note := coalesce(nullif(current_setting('app.movement_note', true), ''), 'Automatic stock change');

  IF v_type = 'sale' THEN
    IF v_order_id IS NULL OR v_delta >= 0 THEN
      RAISE EXCEPTION 'Sale inventory movement requires an order and a stock decrease';
    END IF;
  END IF;

  IF v_type IN ('restock','return','cancel_restock') AND v_delta <= 0 THEN
    RAISE EXCEPTION 'This inventory movement type must increase stock';
  END IF;

  INSERT INTO public.inventory_movements (
    product_id,shop_id,order_id,movement_type,qty_delta,note,created_by
  )
  VALUES (
    NEW.id,NEW.shop_id,v_order_id,v_type,v_delta,v_note,auth.uid()
  );

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.record_stock_change() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.seller_adjust_stock(
  p_product_id uuid,
  p_delta numeric,
  p_note text DEFAULT NULL
)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_product public.products%ROWTYPE;
  v_new_stock numeric;
  v_type text;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() THEN
    RAISE EXCEPTION 'Active authenticated account required';
  END IF;
  IF p_delta IS NULL OR p_delta=0 OR p_delta='NaN'::numeric OR abs(p_delta)>1000000 OR p_delta<>round(p_delta,3) THEN
    RAISE EXCEPTION 'Stock adjustment must be a non-zero finite quantity with at most 3 decimals';
  END IF;

  SELECT * INTO v_product
  FROM public.products
  WHERE id=p_product_id AND deleted_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active product not found';
  END IF;

  IF NOT qamvio_private.is_admin() AND NOT qamvio_private.can_edit_shop(v_product.shop_id) THEN
    RAISE EXCEPTION 'You cannot adjust stock for this shop';
  END IF;

  v_new_stock := v_product.stock_qty + p_delta;
  IF v_new_stock < 0 THEN
    RAISE EXCEPTION 'Stock cannot become negative';
  END IF;

  v_type := CASE WHEN p_delta > 0 THEN 'restock' ELSE 'adjustment' END;
  PERFORM set_config('app.movement_type',v_type,true);
  PERFORM set_config('app.order_id','',true);
  PERFORM set_config('app.movement_note',coalesce(nullif(p_note,''),'Manual stock adjustment'),true);

  UPDATE public.products SET stock_qty=v_new_stock WHERE id=p_product_id;
  RETURN v_new_stock;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.seller_adjust_stock(uuid,numeric,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.seller_adjust_stock(uuid,numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_seller_adjust_stock(
  p_product_id uuid,
  p_delta numeric,
  p_note text DEFAULT NULL
)
RETURNS numeric
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.seller_adjust_stock(p_product_id,p_delta,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_seller_adjust_stock(uuid,numeric,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_seller_adjust_stock(uuid,numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.soft_delete_product(p_product_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_shop_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() THEN
    RAISE EXCEPTION 'Active authenticated account required';
  END IF;
  SELECT shop_id INTO v_shop_id
  FROM public.products WHERE id=p_product_id AND deleted_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active product not found';
  END IF;
  IF NOT qamvio_private.is_admin() AND NOT qamvio_private.can_edit_shop(v_shop_id) THEN
    RAISE EXCEPTION 'You cannot delete this product';
  END IF;
  UPDATE public.products SET deleted_at=now(),is_listed=false WHERE id=p_product_id;
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.soft_delete_product(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.soft_delete_product(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_seller_soft_delete_product(p_product_id uuid)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.soft_delete_product(p_product_id);
$$;
REVOKE ALL ON FUNCTION public.qm_seller_soft_delete_product(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_seller_soft_delete_product(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_manage_category(
  p_name_en text,
  p_name_ps text,
  p_name_fa text,
  p_name_ur text,
  p_parent_id uuid DEFAULT NULL,
  p_is_active boolean DEFAULT true,
  p_category_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
  v_id uuid;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF nullif(btrim(p_name_en),'') IS NULL OR nullif(btrim(p_name_ps),'') IS NULL
     OR nullif(btrim(p_name_fa),'') IS NULL OR nullif(btrim(p_name_ur),'') IS NULL THEN
    RAISE EXCEPTION 'Category names are required in all four languages';
  END IF;
  IF p_parent_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.categories WHERE id=p_parent_id) THEN
    RAISE EXCEPTION 'Parent category not found';
  END IF;
  IF p_category_id IS NOT NULL THEN
    SELECT to_jsonb(c) INTO v_old FROM public.categories c WHERE id=p_category_id FOR UPDATE;
    IF v_old IS NULL THEN RAISE EXCEPTION 'Category not found'; END IF;
    IF p_parent_id=p_category_id THEN RAISE EXCEPTION 'Category cannot be its own parent'; END IF;
    IF p_parent_id IS NOT NULL AND EXISTS (
      WITH RECURSIVE descendants(id) AS (
        SELECT id FROM public.categories WHERE id=p_category_id
        UNION ALL
        SELECT c.id FROM public.categories c JOIN descendants d ON c.parent_id=d.id
      )
      SELECT 1 FROM descendants WHERE id=p_parent_id
    ) THEN
      RAISE EXCEPTION 'Category hierarchy cycle detected';
    END IF;

    UPDATE public.categories
    SET parent_id=p_parent_id,name_en=btrim(p_name_en),name_ps=btrim(p_name_ps),
        name_fa=btrim(p_name_fa),name_ur=btrim(p_name_ur),is_active=p_is_active
    WHERE id=p_category_id;
    v_id := p_category_id;
  ELSE
    INSERT INTO public.categories(parent_id,name_en,name_ps,name_fa,name_ur,is_active)
    VALUES (p_parent_id,btrim(p_name_en),btrim(p_name_ps),btrim(p_name_fa),btrim(p_name_ur),p_is_active)
    RETURNING id INTO v_id;
  END IF;

  SELECT to_jsonb(c) INTO v_new FROM public.categories c WHERE id=v_id;
  PERFORM qamvio_private.write_admin_audit(
    CASE WHEN p_category_id IS NULL THEN 'category_created' ELSE 'category_updated' END,
    'categories',v_id,v_old,v_new
  );
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_manage_category(text,text,text,text,uuid,boolean,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_manage_category(text,text,text,text,uuid,boolean,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_manage_category(
  p_name_en text,
  p_name_ps text,
  p_name_fa text,
  p_name_ur text,
  p_parent_id uuid DEFAULT NULL,
  p_is_active boolean DEFAULT true,
  p_category_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_manage_category(p_name_en,p_name_ps,p_name_fa,p_name_ur,p_parent_id,p_is_active,p_category_id);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_manage_category(text,text,text,text,uuid,boolean,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_manage_category(text,text,text,text,uuid,boolean,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_manage_delivery_zone(
  p_name text,
  p_province text,
  p_district text,
  p_base_fee bigint,
  p_per_kg_fee bigint,
  p_free_above bigint,
  p_min_order bigint,
  p_is_active boolean DEFAULT true,
  p_zone_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
  v_id uuid;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF nullif(btrim(p_name),'') IS NULL OR nullif(btrim(p_province),'') IS NULL OR nullif(btrim(p_district),'') IS NULL THEN
    RAISE EXCEPTION 'Zone name, province and district are required';
  END IF;
  IF p_base_fee<0 OR p_per_kg_fee<0 OR p_min_order<0 OR (p_free_above IS NOT NULL AND p_free_above<0) THEN
    RAISE EXCEPTION 'Zone fees and minimum order cannot be negative';
  END IF;

  IF p_zone_id IS NOT NULL THEN
    SELECT to_jsonb(z) INTO v_old FROM public.delivery_zones z WHERE id=p_zone_id FOR UPDATE;
    IF v_old IS NULL THEN RAISE EXCEPTION 'Delivery zone not found'; END IF;
    UPDATE public.delivery_zones
    SET name=btrim(p_name),province=btrim(p_province),district=btrim(p_district),
        base_fee=p_base_fee,per_kg_fee=p_per_kg_fee,free_above=p_free_above,
        min_order=p_min_order,is_active=p_is_active
    WHERE id=p_zone_id;
    v_id := p_zone_id;
  ELSE
    INSERT INTO public.delivery_zones(name,province,district,base_fee,per_kg_fee,free_above,min_order,is_active)
    VALUES (btrim(p_name),btrim(p_province),btrim(p_district),p_base_fee,p_per_kg_fee,p_free_above,p_min_order,p_is_active)
    RETURNING id INTO v_id;
  END IF;

  SELECT to_jsonb(z) INTO v_new FROM public.delivery_zones z WHERE id=v_id;
  PERFORM qamvio_private.write_admin_audit(
    CASE WHEN p_zone_id IS NULL THEN 'delivery_zone_created' ELSE 'delivery_zone_updated' END,
    'delivery_zones',v_id,v_old,v_new
  );
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_manage_delivery_zone(text,text,text,bigint,bigint,bigint,bigint,boolean,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_manage_delivery_zone(text,text,text,bigint,bigint,bigint,bigint,boolean,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_manage_delivery_zone(
  p_name text,
  p_province text,
  p_district text,
  p_base_fee bigint,
  p_per_kg_fee bigint,
  p_free_above bigint,
  p_min_order bigint,
  p_is_active boolean DEFAULT true,
  p_zone_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_manage_delivery_zone(
    p_name,p_province,p_district,p_base_fee,p_per_kg_fee,p_free_above,p_min_order,p_is_active,p_zone_id
  );
$$;
REVOKE ALL ON FUNCTION public.qm_admin_manage_delivery_zone(text,text,text,bigint,bigint,bigint,bigint,boolean,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_manage_delivery_zone(text,text,text,bigint,bigint,bigint,bigint,boolean,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_set_default_commission(p_commission_pct numeric)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  IF p_commission_pct IS NULL OR p_commission_pct<0 OR p_commission_pct>100 THEN
    RAISE EXCEPTION 'Commission percentage must be between 0 and 100';
  END IF;

  SELECT value INTO v_old FROM public.platform_settings WHERE key='default_commission_pct' FOR UPDATE;
  INSERT INTO public.platform_settings(key,value,updated_by)
  VALUES ('default_commission_pct',to_jsonb(p_commission_pct),auth.uid())
  ON CONFLICT (key) DO UPDATE SET value=EXCLUDED.value,updated_by=EXCLUDED.updated_by,updated_at=now();

  SELECT value INTO v_new FROM public.platform_settings WHERE key='default_commission_pct';
  PERFORM qamvio_private.write_admin_audit(
    'default_commission_updated','platform_settings',NULL,
    jsonb_build_object('default_commission_pct',v_old),
    jsonb_build_object('default_commission_pct',v_new)
  );
  RETURN p_commission_pct;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_set_default_commission(numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_set_default_commission(numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_set_default_commission(p_commission_pct numeric)
RETURNS numeric
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_set_default_commission(p_commission_pct);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_set_default_commission(numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_set_default_commission(numeric) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.admin_moderate_review(p_review_id uuid,p_is_visible boolean,p_note text DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN
    RAISE EXCEPTION 'Administrator permission required';
  END IF;
  SELECT to_jsonb(r) INTO v_old FROM public.reviews r WHERE id=p_review_id FOR UPDATE;
  IF v_old IS NULL THEN RAISE EXCEPTION 'Review not found'; END IF;

  UPDATE public.reviews SET is_visible=p_is_visible WHERE id=p_review_id;
  SELECT to_jsonb(r) INTO v_new FROM public.reviews r WHERE id=p_review_id;
  PERFORM qamvio_private.write_admin_audit(
    CASE WHEN p_is_visible THEN 'review_published' ELSE 'review_hidden' END,
    'reviews',p_review_id,v_old,v_new
  );
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.admin_moderate_review(uuid,boolean,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.admin_moderate_review(uuid,boolean,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_admin_moderate_review(p_review_id uuid,p_is_visible boolean,p_note text DEFAULT NULL)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.admin_moderate_review(p_review_id,p_is_visible,p_note);
$$;
REVOKE ALL ON FUNCTION public.qm_admin_moderate_review(uuid,boolean,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_admin_moderate_review(uuid,boolean,text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.rider_set_availability(p_is_available boolean)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('rider') THEN
    RAISE EXCEPTION 'Active rider account required';
  END IF;
  IF p_is_available AND EXISTS (
    SELECT 1 FROM public.deliveries WHERE rider_id=auth.uid() AND status IN ('assigned','picked_up')
  ) THEN
    RAISE EXCEPTION 'Complete or reassign your active delivery before becoming available';
  END IF;
  UPDATE public.riders SET is_available=p_is_available WHERE user_id=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'Rider profile not found'; END IF;
  RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_set_availability(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_set_availability(boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.qm_rider_set_availability(p_is_available boolean)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT qamvio_private.rider_set_availability(p_is_available);
$$;
REVOKE ALL ON FUNCTION public.qm_rider_set_availability(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.qm_rider_set_availability(boolean) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.can_manage_product_media(p_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_shop uuid;
  v_product uuid;
BEGIN
  IF p_name IS NULL OR array_length(string_to_array(p_name,'/'),1)<3 THEN RETURN false; END IF;
  IF split_part(p_name,'/',1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_name,'/',2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_shop := split_part(p_name,'/',1)::uuid;
  v_product := split_part(p_name,'/',2)::uuid;
  RETURN EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id=v_product AND p.shop_id=v_shop
      AND qamvio_private.can_edit_product(p.id)
  );
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_manage_product_media(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_manage_product_media(text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.can_manage_shop_asset(p_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_shop uuid;
BEGIN
  IF p_name IS NULL OR array_length(string_to_array(p_name,'/'),1)<2
     OR split_part(p_name,'/',1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_shop := split_part(p_name,'/',1)::uuid;
  RETURN qamvio_private.can_edit_shop(v_shop) OR qamvio_private.is_admin();
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_manage_shop_asset(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_manage_shop_asset(text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.can_access_delivery_proof(p_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery uuid;
  v_order uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR p_name IS NULL
     OR split_part(p_name,'/',1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_delivery := split_part(p_name,'/',1)::uuid;
  SELECT order_id INTO v_order FROM public.deliveries WHERE id=v_delivery;
  IF v_order IS NULL THEN RETURN false; END IF;
  RETURN qamvio_private.is_admin()
      OR qamvio_private.is_assigned_rider(v_delivery)
      OR qamvio_private.order_party(v_order);
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_access_delivery_proof(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_access_delivery_proof(text) TO authenticated;

CREATE OR REPLACE FUNCTION qamvio_private.can_upload_delivery_proof(p_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delivery uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('rider')
     OR p_name IS NULL
     OR split_part(p_name,'/',1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_delivery := split_part(p_name,'/',1)::uuid;
  RETURN EXISTS (
    SELECT 1 FROM public.deliveries d
    WHERE d.id=v_delivery AND d.rider_id=auth.uid() AND d.status IN ('assigned','picked_up')
  );
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.can_upload_delivery_proof(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.can_upload_delivery_proof(text) TO authenticated;

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES
  ('product-media','product-media',true,5242880,ARRAY['image/jpeg','image/png','image/webp']),
  ('shop-assets','shop-assets',true,5242880,ARRAY['image/jpeg','image/png','image/webp']),
  ('delivery-proofs','delivery-proofs',false,5242880,ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO UPDATE
SET public=EXCLUDED.public,
    file_size_limit=EXCLUDED.file_size_limit,
    allowed_mime_types=EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS qm_product_media_public_read ON storage.objects;
CREATE POLICY qm_product_media_public_read ON storage.objects
FOR SELECT TO anon,authenticated
USING (bucket_id='product-media');

DROP POLICY IF EXISTS qm_product_media_insert ON storage.objects;
CREATE POLICY qm_product_media_insert ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (bucket_id='product-media' AND qamvio_private.can_manage_product_media(name));

DROP POLICY IF EXISTS qm_product_media_update ON storage.objects;
CREATE POLICY qm_product_media_update ON storage.objects
FOR UPDATE TO authenticated
USING (bucket_id='product-media' AND qamvio_private.can_manage_product_media(name))
WITH CHECK (bucket_id='product-media' AND qamvio_private.can_manage_product_media(name));

DROP POLICY IF EXISTS qm_product_media_delete ON storage.objects;
CREATE POLICY qm_product_media_delete ON storage.objects
FOR DELETE TO authenticated
USING (bucket_id='product-media' AND qamvio_private.can_manage_product_media(name));

DROP POLICY IF EXISTS qm_shop_assets_public_read ON storage.objects;
CREATE POLICY qm_shop_assets_public_read ON storage.objects
FOR SELECT TO anon,authenticated
USING (bucket_id='shop-assets');

DROP POLICY IF EXISTS qm_shop_assets_insert ON storage.objects;
CREATE POLICY qm_shop_assets_insert ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (bucket_id='shop-assets' AND qamvio_private.can_manage_shop_asset(name));

DROP POLICY IF EXISTS qm_shop_assets_update ON storage.objects;
CREATE POLICY qm_shop_assets_update ON storage.objects
FOR UPDATE TO authenticated
USING (bucket_id='shop-assets' AND qamvio_private.can_manage_shop_asset(name))
WITH CHECK (bucket_id='shop-assets' AND qamvio_private.can_manage_shop_asset(name));

DROP POLICY IF EXISTS qm_shop_assets_delete ON storage.objects;
CREATE POLICY qm_shop_assets_delete ON storage.objects
FOR DELETE TO authenticated
USING (bucket_id='shop-assets' AND qamvio_private.can_manage_shop_asset(name));

DROP POLICY IF EXISTS qm_delivery_proofs_read ON storage.objects;
CREATE POLICY qm_delivery_proofs_read ON storage.objects
FOR SELECT TO authenticated
USING (bucket_id='delivery-proofs' AND qamvio_private.can_access_delivery_proof(name));

DROP POLICY IF EXISTS qm_delivery_proofs_insert ON storage.objects;
CREATE POLICY qm_delivery_proofs_insert ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (bucket_id='delivery-proofs' AND qamvio_private.can_upload_delivery_proof(name));

DROP POLICY IF EXISTS qm_delivery_proofs_update ON storage.objects;
CREATE POLICY qm_delivery_proofs_update ON storage.objects
FOR UPDATE TO authenticated
USING (bucket_id='delivery-proofs' AND qamvio_private.can_upload_delivery_proof(name))
WITH CHECK (bucket_id='delivery-proofs' AND qamvio_private.can_upload_delivery_proof(name));

DROP POLICY IF EXISTS qm_public_reviews_read ON public.reviews;
CREATE POLICY qm_public_reviews_read ON public.reviews
FOR SELECT TO anon,authenticated
USING (is_visible AND qamvio_private.public_shop(shop_id));

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname='qm_auth_user_created' AND tgrelid='auth.users'::regclass AND NOT tgisinternal
  ) THEN RAISE EXCEPTION 'Auth profile trigger missing'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname='qm_auth_phone_sync' AND tgrelid='auth.users'::regclass AND NOT tgisinternal
  ) THEN RAISE EXCEPTION 'Verified phone sync trigger missing'; END IF;

  IF (SELECT count(*) FROM storage.buckets WHERE id IN ('product-media','shop-assets','delivery-proofs')) <> 3 THEN
    RAISE EXCEPTION 'Storage buckets were not created';
  END IF;

  IF has_function_privilege('anon','public.qm_admin_set_user_role(uuid,text,boolean)','EXECUTE')
     OR has_function_privilege('anon','public.qm_admin_approve_shop(uuid,text,numeric,text)','EXECUTE')
     OR has_function_privilege('anon','public.qm_admin_manage_delivery_zone(text,text,text,bigint,bigint,bigint,bigint,boolean,uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous role has an administrative RPC grant';
  END IF;

  IF NOT has_function_privilege('anon','public.qm_normalize_phone(text)','EXECUTE') THEN
    RAISE EXCEPTION 'Anonymous phone normalizer is not callable';
  END IF;
END;
$$;
