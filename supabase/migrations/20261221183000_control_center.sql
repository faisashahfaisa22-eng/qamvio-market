begin;
create table qamvio_private.dispatch_position (
 rider uuid primary key references public.riders(user_id) on delete cascade,
 lat double precision not null check(lat between -90 and 90),
 lng double precision not null check(lng between -180 and 180),
 updated timestamptz not null default clock_timestamp()
);
alter table qamvio_private.dispatch_position enable row level security;
revoke all on qamvio_private.dispatch_position from public,anon,authenticated;

create function qamvio_private.dispatch_update(x double precision, y double precision)
returns boolean language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); ready boolean;
begin
 if uid is null then raise exception 'Sign in'; end if;
 select is_available into ready from public.riders where user_id=uid for update;
 if x is null or y is null or ready is null or not qamvio_private.has_role('rider')
 or not (ready or exists(select from public.deliveries where rider_id=uid and status in ('assigned','picked_up'))) then
   delete from qamvio_private.dispatch_position where rider=uid;
   return false;
 end if;
 update public.riders set last_seen_at=now() where user_id=uid;
 insert into qamvio_private.dispatch_position as pos(rider,lat,lng) values(uid,x,y)
 on conflict(rider) do update set lat=x,lng=y,updated=clock_timestamp()
 where pos.updated < now()-interval '3 seconds';
 return true;
end $$;

create function qamvio_private.dispatch_offline() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if not new.is_available and not exists(select from public.deliveries where rider_id=new.user_id and status in ('assigned','picked_up')) then
   delete from qamvio_private.dispatch_position where rider=new.user_id;
 end if;
 return new;
end $$;
revoke all on function qamvio_private.dispatch_offline() from public,anon,authenticated;
create trigger dispatch_offline after update of is_available on public.riders
for each row execute function qamvio_private.dispatch_offline();

create function qamvio_private.control_center(op text, target uuid, data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; ord public.orders; old_item public.products; who uuid; amount int; v_note text:=btrim(data->>'body');
begin
 if auth.uid() is null or qamvio_private.is_admin() is not true then raise exception 'Admin only'; end if;
 if op='summary' then
   return qamvio_private.admin_dashboard_summary() || jsonb_build_object(
   'earned',(select coalesce(sum(commission_amount),0) from public.orders where status='delivered'),
   'commission',(select value from public.platform_settings where key='default_commission_pct'));
 elsif op='fleet' then
   select coalesce(jsonb_agg(x order by x.name),'[]') into result from (
     select r.user_id id,coalesce(nullif(u.full_name,''),r.vehicle_no,left(r.user_id::text,8)) as name,
       r.zone_id,z.name zone,r.vehicle_no,r.last_seen_at,
       case when d.id is not null then 'busy' when r.is_available and r.last_seen_at>=now()-interval '90 seconds' then 'online' else 'offline' end status,
       g.lat,g.lng,g.updated,o.order_no,s.name shop,s.lat shop_lat,s.lng shop_lng,
       o.delivery_lat buyer_lat,o.delivery_lng buyer_lng,d.status stage
     from public.riders r join public.users u on u.id=r.user_id and u.is_active
     join public.delivery_zones z on z.id=r.zone_id
     left join public.deliveries d on d.rider_id=r.user_id and d.status in ('assigned','picked_up')
     left join public.orders o on o.id=d.order_id and o.status in ('ready','out_for_delivery')
     left join public.shops s on s.id=o.shop_id
     left join qamvio_private.dispatch_position g on g.rider=r.user_id and g.updated>=now()-interval '60 seconds'
       and (r.is_available or d.id is not null) and r.last_seen_at>=now()-interval '90 seconds'
     where exists(select from public.user_roles where user_id=r.user_id and role='rider')
     and (target is null or r.zone_id=(select delivery_zone_id from public.orders where id=target))
   ) x;
   return result;
 elsif op='pickup' then
   select jsonb_build_object('lat',s.lat,'lng',s.lng,'name',s.name) into result
     from public.orders o join public.shops s on s.id=o.shop_id where o.id=target and o.status='ready';
   return result;
 elsif op='assign' then
   perform 1 from public.orders where id=target and status='ready' for update;
   if not found then raise exception 'Order no longer ready'; end if;
   who:=(data->>'rider')::uuid;
   perform 1 from public.riders where user_id=who and is_available and last_seen_at>=now()-interval '90 seconds' for update;
   if not found or exists(select from public.deliveries where rider_id=who and status in ('assigned','picked_up'))
      or not exists(select from public.deliveries where order_id=target and rider_id is null and status='assigned')
     then raise exception 'Assignment changed'; end if;
   return to_jsonb(qamvio_private.admin_assign_delivery(target,who));
 elsif op='products' then
   select coalesce(jsonb_agg(x),'[]') into result from (
    select p.id,p.name,s.name shop,p.price,p.regular_price,p.stock_qty,p.is_listed from public.products p
    join public.shops s on s.id=p.shop_id where p.deleted_at is null and (target is null or s.id=target)
    and concat_ws(' ',p.name,s.name) ilike '%'||coalesce(data->>'q','')||'%'
    order by p.updated_at desc,p.id limit 50 offset greatest(0,(data->>'offset')::int)
   ) x;
   return result;
 elsif op='zones' then
   return (select coalesce(jsonb_agg(z order by z.name),'[]') from public.delivery_zones z);
 elsif op='categories' then
   return (select coalesce(jsonb_agg(c order by c.name_ps),'[]') from public.categories c);
 elsif op='sales' then
   return (select jsonb_build_object('count',count(*),'revenue',coalesce(sum(subtotal-discount),0),
     'fees',coalesce(sum(commission_amount),0)) from public.orders where shop_id=target and status='delivered');
 elsif op='shop_gps' then
   if data->>'lat' is null or data->>'lng' is null then raise exception 'Coordinates required'; end if;
   update public.shops set lat=(data->>'lat')::numeric,lng=(data->>'lng')::numeric where id=target;
   if not found then raise exception 'Shop missing'; end if;
 elsif op in ('visibility','discount','restore') then
   select * into strict old_item from public.products where id=target and deleted_at is null for update;
   if old_item.price is distinct from (data->>'current')::bigint then raise exception 'Price changed'; end if;
   if op='visibility' then update public.products set is_listed=(data->>'show')::boolean where id=target;
   elsif op='restore' and old_item.regular_price is not null then
     update public.products set price=regular_price,regular_price=null where id=target;
   elsif op='discount' and old_item.regular_price is null then
     update public.products set regular_price=price,price=(data->>'price')::bigint where id=target;
   else raise exception 'Offer changed'; end if;
 elsif op='notice' then
   if coalesce(length(v_note),0) not between 1 and 500 or coalesce(length(btrim(data->>'title')),0) not between 1 and 90 then raise exception 'Invalid notice'; end if;
   insert into public.notifications(user_id,title,body)
   select u.id,btrim(data->>'title'),v_note from public.users u where u.is_active and
   (u.id=target or (target is null and (data->>'group'='all' or exists(
     select from public.user_roles ur where ur.user_id=u.id and ur.role=data->>'group'))));
   get diagnostics amount = row_count;
   if amount=0 then raise exception 'No recipients'; end if;
 elsif op='cancel' then
   select * into strict ord from public.orders where id=target for update;
   if ord.status not in ('placed','accepted','preparing','ready') or ord.payment_status<>'unpaid' or coalesce(length(v_note),0) not between 1 and 300 then raise exception 'Cannot cancel'; end if;
   perform 1 from public.deliveries where order_id=target for update;
   if exists(select from public.deliveries where order_id=target and (rider_id is not null or status='picked_up')) then raise exception 'Already assigned'; end if;
   perform set_config('app.movement_type','cancel_restock',true);
   perform set_config('app.order_id',target::text,true);
   perform set_config('app.movement_note','Admin cancellation',true);
   update public.products p set stock_qty=p.stock_qty+i.qty from public.order_items i where i.order_id=target and p.id=i.product_id;
   update public.orders set status='cancelled',cancelled_by=auth.uid(),cancel_reason=v_note where id=target;
   update public.deliveries set status='failed' where order_id=target;
   update public.payments set status='failed' where order_id=target and status='pending';
   insert into public.order_status_history(order_id,status,changed_by,note) values(target,'cancelled',auth.uid(),v_note);
   insert into public.notifications(user_id,title,body) select id,ord.order_no||' لغوه شو',v_note from public.users
    where id in (ord.buyer_id,(select owner_id from public.shops where id=ord.shop_id));
 else raise exception 'Unknown operation'; end if;
 perform qamvio_private.write_admin_audit('console_'||op,'control_center',target,null,data);
 return to_jsonb(coalesce(amount,1));
end $$;
create function public.qm_dispatch_update(x double precision,y double precision) returns boolean
 language sql security invoker set search_path='' as $$ select qamvio_private.dispatch_update(x,y) $$;
revoke all on function public.qm_dispatch_update(double precision,double precision),qamvio_private.dispatch_update(double precision,double precision) from public,anon;
grant execute on function public.qm_dispatch_update(double precision,double precision),qamvio_private.dispatch_update(double precision,double precision) to authenticated;
create function public.qm_control_center(op text,target uuid default null,data jsonb default '{}') returns jsonb
 language sql security invoker set search_path='' as $$ select qamvio_private.control_center(op,target,data) $$;
revoke all on function public.qm_control_center(text,uuid,jsonb),qamvio_private.control_center(text,uuid,jsonb) from public,anon;
grant execute on function public.qm_control_center(text,uuid,jsonb),qamvio_private.control_center(text,uuid,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
