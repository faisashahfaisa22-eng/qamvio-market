begin;
set local lock_timeout='5s';
create table qamvio_private.order_contacts(
 ticket uuid primary key references public.orders(id) on delete cascade,
 recipient text not null check(length(recipient) between 2 and 80),
 phone text not null check(phone ~ '^[+]937[0-9]{8}$'));
create table qamvio_private.delivery_estimates(
 shop uuid primary key references public.shops(id) on delete cascade,
 minutes integer not null check(minutes between 1 and 43200));
alter table qamvio_private.delivery_estimates enable row level security;
revoke all on qamvio_private.delivery_estimates from public,anon,authenticated;
create table qamvio_private.phone_policy(singleton boolean primary key check(singleton),required boolean not null);
insert into qamvio_private.phone_policy values(true,false);
alter table qamvio_private.phone_policy enable row level security;
alter table qamvio_private.order_contacts enable row level security;
revoke all on qamvio_private.order_contacts,qamvio_private.phone_policy from public,anon,authenticated;

create function qamvio_private.check_verified_contact() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if (select required from qamvio_private.phone_policy) and not exists(
 select from auth.users where id=new.buyer_id and phone_confirmed_at is not null and phone ~ '^[+]?937[0-9]{8}$') then
 raise exception 'Verify phone'; end if;
 return new;
end $$;
revoke all on function qamvio_private.check_verified_contact() from public,anon,authenticated;
create trigger verify_buyer_phone before insert on public.orders for each row execute function qamvio_private.check_verified_contact();

create function qamvio_private.purchase(op text,target uuid,data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 uid uuid:=auth.uid(); num text:=data->>'phone'; person text:=btrim(data->>'recipient'); result jsonb; oid uuid; needed boolean; replay boolean;
begin
 if uid is null or qamvio_private.active_user() is not true then raise exception 'Sign in'; end if;
 select required into strict needed from qamvio_private.phone_policy;
 if op='policy' then return jsonb_build_object('otp',needed);
 elsif op='configure' and qamvio_private.is_admin() then
   update qamvio_private.phone_policy set required=(data->>'otp')::boolean;
   return data;
 elsif op='estimate' and qamvio_private.has_role('seller') and exists(
   select from public.shops where id=target and owner_id=uid and status='approved') then
   insert into qamvio_private.delivery_estimates values(target,(data->>'minutes')::int)
    on conflict(shop) do update set minutes=excluded.minutes;
   return data;
 elsif op='timing' then
   return coalesce((select jsonb_build_object('prep',h.prep,'eta',e.minutes)
   from public.shops s left join qamvio_private.hours h on h.shop=s.id
   left join qamvio_private.delivery_estimates e on e.shop=s.id
   where s.id=target and s.status='approved' and qamvio_private.public_shop(s.id)),'{}'::jsonb);
 elsif op='shops' then
   return coalesce((select jsonb_object_agg(s.id,jsonb_build_object('name',s.name,'eta',e.minutes,
     'rating',(select round(avg(r.rating),1) from public.reviews r where r.shop_id=s.id and r.is_visible)))
    from public.shops s left join qamvio_private.delivery_estimates e on e.shop=s.id
    where s.id in (select value::uuid from jsonb_array_elements_text(data->'ids') limit 100)
     and s.status='approved' and qamvio_private.public_shop(s.id)),'{}'::jsonb);
 elsif op='returns' then
   return coalesce((select jsonb_agg(jsonb_build_object('amount',r.amount,'status',r.status) order by r.requested_at desc)
    from public.refunds r join public.orders o on o.id=r.order_id where o.buyer_id=uid and o.id=target),'[]'::jsonb);
 elsif op='contact' and qamvio_private.has_role('seller') then
   return coalesce((select jsonb_build_object('phone',c.phone,'recipient',c.recipient)
   from qamvio_private.order_contacts c join public.orders o on c.ticket=o.id join public.shops s on o.shop_id=s.id
   where o.id=target and s.owner_id=uid and s.status='approved' and o.status in ('placed','accepted','ready','preparing','out_for_delivery')),'{}'::jsonb);
 elsif op='checkout' and qamvio_private.has_role('buyer') then
   if num is null or num !~ '^[+]937[0-9]{8}$' or person is null or length(person) not between 2 and 80 or data->>'total' is null then raise exception 'Contact required'; end if;
   perform pg_advisory_xact_lock(hashtextextended(uid::text||(data->>'token')::uuid::text,0));
   replay:=exists(select from qamvio_private.checkout_receipts where buyer=uid and token=(data->>'token')::uuid);
   if not replay and needed and not exists(select from auth.users where id=uid and phone_confirmed_at is not null and ltrim(phone,'+')=substr(num,2)) then raise exception 'Verify phone'; end if;
   result:=qamvio_private.market_ops('checkout',target,data);
   oid:=(result->>'order_id')::uuid;
   if (result->>'total')::bigint is distinct from (data->>'total')::bigint then raise exception 'Quote changed'; end if;
   if replay then
    if not exists(select from qamvio_private.order_contacts where ticket=oid and phone=num and recipient=person) then raise exception 'Changed request'; end if;
   else
    insert into qamvio_private.order_contacts values(oid,person,num);
   end if;
   return result;
 end if;
 raise exception 'Access denied';
end $$;
create function public.qm_purchase(op text,target uuid,data jsonb) returns jsonb language sql security invoker set search_path='' as $$
 select qamvio_private.purchase(op,target,data);
$$;
revoke all on function public.qm_purchase(text,uuid,jsonb),qamvio_private.purchase(text,uuid,jsonb) from public,anon;
grant execute on function public.qm_purchase(text,uuid,jsonb),qamvio_private.purchase(text,uuid,jsonb) to authenticated;
CREATE OR REPLACE FUNCTION qamvio_private.rider_order_details_v2()
RETURNS TABLE(
  delivery_id uuid,
  order_id uuid,
  order_no text,
  buyer_name text,
  buyer_phone text,
  province text,
  district text,
  street text,
  lat numeric,
  lng numeric,
  cod_to_collect bigint,
  delivery_status text,
  items jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user()
     OR (NOT qamvio_private.is_admin() AND NOT qamvio_private.has_role('rider')) THEN
    RAISE EXCEPTION 'Active rider or administrator account required';
  END IF;

  RETURN QUERY
  SELECT
    d.id,o.id,o.order_no,coalesce(c.recipient,u.full_name),coalesce(c.phone,u.phone),
    o.delivery_province,o.delivery_district,o.delivery_street,
    o.delivery_lat,o.delivery_lng,d.cod_to_collect,d.status,
    coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'product_name',oi.product_name,
        'unit',oi.unit,
        'qty',oi.qty,
        'unit_price',oi.unit_price,
        'line_total',oi.line_total
      ) ORDER BY oi.created_at)
      FROM public.order_items oi WHERE oi.order_id=o.id
    ),'[]'::jsonb)
  FROM public.deliveries d
  JOIN public.orders o ON o.id=d.order_id
  JOIN public.users u ON u.id=o.buyer_id
  LEFT JOIN qamvio_private.order_contacts c ON c.ticket=o.id
  WHERE d.status IN ('assigned','picked_up')
    AND o.status NOT IN ('cancelled','refunded','delivered')
    AND (
      qamvio_private.is_admin()
      OR (d.rider_id=auth.uid() AND qamvio_private.has_role('rider'))
    );
END;
$$;
REVOKE ALL ON FUNCTION qamvio_private.rider_order_details_v2() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION qamvio_private.rider_order_details_v2() TO authenticated;
commit;
