-- Review and test in staging before deployment. Prepaid orders only.
create or replace function qamvio_private.rider_available_jobs()
returns table(order_id uuid, order_no text, district text, delivery_fee bigint)
language sql stable security definer set search_path = '' as $$
 select o.id,o.order_no,o.delivery_district,o.delivery_fee
 from public.orders o join public.deliveries d on d.order_id=o.id
 join public.riders r on r.user_id=auth.uid() and r.zone_id=o.delivery_zone_id
 where qamvio_private.active_user() and qamvio_private.has_role('rider')
 and r.is_available and o.status='ready' and o.payment_status='paid'
 and d.rider_id is null
 and not exists(select 1 from public.deliveries x where x.rider_id=r.user_id and x.status in ('assigned','picked_up'))
$$;
create or replace function qamvio_private.rider_claim_job(p_order_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare r public.riders%rowtype; o public.orders%rowtype; v_id uuid;
begin
 if auth.uid() is null or not qamvio_private.active_user() or not qamvio_private.has_role('rider') then raise exception 'Approved rider required'; end if;
 select * into o from public.orders where id=p_order_id for update;
 if not found or o.status<>'ready' or o.payment_status<>'paid' then raise exception 'Order unavailable'; end if;
 select * into r from public.riders where user_id=auth.uid() for update;
 if not found or not r.is_available or r.zone_id is distinct from o.delivery_zone_id then raise exception 'Rider unavailable'; end if;
 if exists(select 1 from public.deliveries where rider_id=auth.uid() and status in ('assigned','picked_up')) then raise exception 'Active delivery exists'; end if;
 update public.deliveries set rider_id=auth.uid(),status='assigned',cod_to_collect=0,cod_collected=0
 where order_id=o.id and rider_id is null and status not in ('picked_up','delivered') returning id into v_id;
 if v_id is null then raise exception 'Already claimed'; end if;
 update public.riders set is_available=false where user_id=auth.uid();
 return v_id;
end $$;
revoke all on function qamvio_private.rider_available_jobs(), qamvio_private.rider_claim_job(uuid) from public, anon;
grant execute on function qamvio_private.rider_available_jobs(), qamvio_private.rider_claim_job(uuid) to authenticated;
create or replace function public.qm_rider_available_jobs()
returns table(order_id uuid, order_no text, district text, delivery_fee bigint)
language sql stable security invoker set search_path='' as $$ select * from qamvio_private.rider_available_jobs() $$;
create or replace function public.qm_rider_claim_job(p_order_id uuid)
returns uuid language sql security invoker set search_path='' as $$ select qamvio_private.rider_claim_job(p_order_id) $$;
revoke all on function public.qm_rider_available_jobs(), public.qm_rider_claim_job(uuid) from public, anon;
grant execute on function public.qm_rider_available_jobs(), public.qm_rider_claim_job(uuid) to authenticated;
