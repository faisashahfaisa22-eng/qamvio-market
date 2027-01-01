begin;
-- Keep the original total and subtotal checks and require exact percentage arithmetic.
alter table public.orders
 drop constraint orders_phase1_discount_zero,
 add column loyalty_pct smallint not null default 0 check(loyalty_pct between 0 and 99),
 add constraint orders_discount_formula check(discount=floor(subtotal::numeric*loyalty_pct/100));
CREATE OR REPLACE FUNCTION qamvio_private.buyer_request_refund(
  p_order_id uuid,
  p_amount bigint,
  p_reason text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_reserved bigint;
  v_refund_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT qamvio_private.active_user() OR NOT qamvio_private.has_role('buyer') THEN
    RAISE EXCEPTION 'Active buyer account required';
  END IF;
  IF p_amount IS NULL OR p_amount<=0 OR nullif(btrim(p_reason),'') IS NULL THEN
    RAISE EXCEPTION 'A positive refund amount and reason are required';
  END IF;

  SELECT * INTO v_order FROM public.orders
  WHERE id=p_order_id AND buyer_id=auth.uid()
  FOR UPDATE;
  IF NOT FOUND OR v_order.status<>'delivered' OR v_order.payment_status<>'paid' THEN
    RAISE EXCEPTION 'Only delivered and paid orders can be refunded';
  END IF;

  SELECT coalesce(sum(amount),0)::bigint INTO v_reserved
  FROM public.refunds
  WHERE order_id=p_order_id AND status IN ('requested','approved','processed');

  IF p_amount > (v_order.subtotal-v_order.discount)-v_reserved THEN
    RAISE EXCEPTION 'Refund exceeds the remaining refundable merchandise amount';
  END IF;

  INSERT INTO public.refunds(order_id,amount,reason,requested_by,status)
  VALUES (p_order_id,p_amount,btrim(p_reason),auth.uid(),'requested')
  RETURNING id INTO v_refund_id;

  INSERT INTO public.notifications(user_id,title,body)
  SELECT s.owner_id,'Refund requested','A buyer requested a refund for order '||v_order.order_no||'.'
  FROM public.shops s WHERE s.id=v_order.shop_id;

  RETURN v_refund_id;
END;
$$;
CREATE OR REPLACE FUNCTION qamvio_private.admin_process_refund(
  p_refund_id uuid,
  p_action text,
  p_note text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_refund public.refunds%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_balance bigint;
  v_refunded bigint;
  v_old jsonb;
  v_new jsonb;
BEGIN
  IF NOT qamvio_private.is_admin() THEN RAISE EXCEPTION 'Administrator permission required'; END IF;
  IF p_action NOT IN ('approve','reject','process') THEN RAISE EXCEPTION 'Action must be approve, reject or process'; END IF;

  SELECT * INTO v_refund FROM public.refunds WHERE id=p_refund_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Refund request not found'; END IF;
  SELECT * INTO v_order FROM public.orders WHERE id=v_refund.order_id FOR UPDATE;
  PERFORM 1 FROM public.shops WHERE id=v_order.shop_id FOR UPDATE;
  v_old := to_jsonb(v_refund);

  IF p_action='approve' THEN
    IF v_refund.status<>'requested' THEN RAISE EXCEPTION 'Only requested refunds can be approved'; END IF;
    UPDATE public.refunds SET status='approved',processed_by=auth.uid(),note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  ELSIF p_action='reject' THEN
    IF v_refund.status NOT IN ('requested','approved') THEN RAISE EXCEPTION 'This refund can no longer be rejected'; END IF;
    UPDATE public.refunds SET status='rejected',processed_by=auth.uid(),processed_at=now(),note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  ELSE
    IF v_refund.status<>'approved' THEN RAISE EXCEPTION 'Only approved refunds can be processed'; END IF;
    SELECT coalesce(balance,0) INTO v_balance FROM public.shop_wallet_balances WHERE shop_id=v_order.shop_id;
    v_balance := coalesce(v_balance,0);
    IF v_balance < v_refund.amount THEN
      RAISE EXCEPTION 'Shop wallet does not have enough available balance for this refund';
    END IF;
    SELECT coalesce(sum(amount),0)::bigint INTO v_refunded
    FROM public.refunds WHERE order_id=v_order.id AND status='processed';
    IF v_refunded + v_refund.amount > (v_order.subtotal-v_order.discount) THEN
      RAISE EXCEPTION 'Processed refunds would exceed the order merchandise subtotal';
    END IF;
    INSERT INTO public.wallet_transactions(shop_id,order_id,type,amount,description,refund_id)
    VALUES (v_order.shop_id,v_order.id,'refund',-v_refund.amount,'Buyer refund processed',v_refund.id);
    UPDATE public.refunds
    SET status='processed',processed_by=auth.uid(),processed_at=now(),
        note=coalesce(nullif(btrim(p_note),''),note)
    WHERE id=p_refund_id;
  END IF;

  SELECT to_jsonb(r) INTO v_new FROM public.refunds r WHERE id=p_refund_id;
  PERFORM qamvio_private.write_admin_audit('refund_'||p_action,'refunds',p_refund_id,v_old,v_new);

  IF p_action='process' THEN
    SELECT coalesce(sum(amount),0)::bigint INTO v_refunded
    FROM public.refunds WHERE order_id=v_order.id AND status='processed';
    IF v_refunded>=(v_order.subtotal-v_order.discount) THEN
      UPDATE public.orders SET status='refunded',payment_status='refunded' WHERE id=v_order.id;
      UPDATE public.payments SET status='refunded',updated_at=now() WHERE order_id=v_order.id;
      INSERT INTO public.order_status_history(order_id,status,changed_by,note)
      VALUES (v_order.id,'refunded',auth.uid(),'Paid merchandise amount fully refunded');
    END IF;
  END IF;

  RETURN CASE p_action WHEN 'approve' THEN 'approved' WHEN 'reject' THEN 'rejected' ELSE 'processed' END;
END;
$$;
create table qamvio_private.checkout_receipts(
 buyer uuid not null references public.users on delete cascade,
 token uuid not null, request jsonb not null, receipt jsonb not null,
 primary key(buyer,token));
create table qamvio_private.hours(
 shop uuid primary key references public.shops on delete cascade,
 opens time not null, closes time not null, prep integer not null check(prep between 1 and 240));
create table qamvio_private.incidents(
 id uuid primary key default gen_random_uuid(), author uuid not null references public.users on delete cascade,
 ticket uuid not null references public.orders on delete cascade, reason text not null check(length(reason) between 3 and 500),
 reported timestamptz not null default now(), resolved timestamptz, handled_by uuid,
 unique(author,ticket,reason));
revoke all on qamvio_private.checkout_receipts,qamvio_private.hours,qamvio_private.incidents from public,anon,authenticated;
alter table qamvio_private.checkout_receipts enable row level security;
alter table qamvio_private.hours enable row level security;
alter table qamvio_private.incidents enable row level security;

create function qamvio_private.shop_open(a time,b time,t time) returns boolean language sql immutable set search_path='' as $$
 select a is null or a=b or case when a<b then t>=a and t<b else t>=a or t<b end
$$;
revoke all on function qamvio_private.shop_open(time,time,time) from public,anon,authenticated;
create function qamvio_private.check_hours() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select from qamvio_private.hours where shop=new.shop_id and not qamvio_private.shop_open(opens,closes,(now() at time zone 'Asia/Kabul')::time))
 then raise exception 'Shop closed'; end if;
 return new;
end $$;
revoke all on function qamvio_private.check_hours() from public,anon,authenticated;
create trigger market_hours before insert on public.orders for each row execute function qamvio_private.check_hours();

-- Percentages are inactive until explicitly configured. A new policy never reprices old orders.
create table qamvio_private.market_rates(
 id bigint generated always as identity primary key, changed_by uuid not null, changed_at timestamptz not null default now(),
 rider_pct int not null check(rider_pct between 0 and 100), loyalty_pct int not null check(loyalty_pct between 0 and 99),
 minimum_points int not null check(minimum_points between 1 and 100000));
create table qamvio_private.daily_costs(
 account uuid not null, business_day date not null, amount bigint not null check(amount>=0),
 recorded_by uuid not null, recorded_at timestamptz not null default now(),primary key(account,business_day));
create table qamvio_private.fees(
 ticket uuid primary key references public.orders on delete cascade, rider_amount bigint check(rider_amount>=0));
alter table qamvio_private.market_rates enable row level security;
alter table qamvio_private.daily_costs enable row level security;
alter table qamvio_private.fees enable row level security;
revoke all on qamvio_private.market_rates,qamvio_private.daily_costs,qamvio_private.fees from public,anon,authenticated;
create function qamvio_private.freeze_fee() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into qamvio_private.fees(ticket,rider_amount)
 select new.id,round(new.delivery_fee::numeric*rider_pct/100) from qamvio_private.market_rates order by id desc limit 1;
 return new;
end $$;
revoke all on function qamvio_private.freeze_fee() from public,anon,authenticated;
create trigger snapshot_fee after insert on public.orders for each row execute function qamvio_private.freeze_fee();

create function qamvio_private.market_ops(op text,target uuid,data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 policy qamvio_private.market_rates; points bigint; saving bigint; account_id uuid; costs bigint; margin bigint;
 uid uuid:=auth.uid(); result jsonb; req jsonb; previous jsonb; token_id uuid;
 local_now timestamp:=now() at time zone 'Asia/Kabul';
 midnight timestamptz:=local_now::date::timestamp at time zone 'Asia/Kabul';
begin
 if uid is null or qamvio_private.active_user() is not true then raise exception 'Sign in'; end if;
 select * into policy from qamvio_private.market_rates order by id desc limit 1;
 if op in ('points','checkout') then
   select count(*) into points from public.orders where buyer_id=uid and status='delivered';
 end if;
 if op='rates' and qamvio_private.is_admin() then
   insert into qamvio_private.market_rates(changed_by,rider_pct,loyalty_pct,minimum_points)
   values(uid,(data->>'rider')::int,(data->>'discount')::int,(data->>'points')::int);
   return '{}'::jsonb;
 elsif op in ('profit','costs') then
   if target is null and qamvio_private.is_admin() then
     account_id:='00000000-0000-0000-0000-000000000000';
     select case when count(*)=count(f.rider_amount) then coalesce(sum(o.delivery_fee+o.commission_amount-o.discount-f.rider_amount),0) end into margin
     from public.orders o left join qamvio_private.fees f on f.ticket=o.id where o.status in ('delivered','refunded') and o.delivered_at>=midnight;
   elsif qamvio_private.has_role('seller') and exists(select from public.shops where id=target and owner_id=uid) and target<>'00000000-0000-0000-0000-000000000000' then
     account_id:=target;
     select coalesce(sum(amount),0) into margin from public.wallet_transactions where shop_id=target and type in ('sale','commission','refund') and created_at>=midnight;
   else raise exception 'Access denied'; end if;
   if op='costs' then
     insert into qamvio_private.daily_costs(account,business_day,amount,recorded_by)
       values(account_id,local_now::date,(data->>'amount')::bigint,uid)
       on conflict(account,business_day) do update set amount=excluded.amount,recorded_by=uid,recorded_at=now();
   end if;
   select amount into costs from qamvio_private.daily_costs where account=account_id and business_day=local_now::date;
   return jsonb_build_object('ټول لګښتونه (AFN)',coalesce(costs::text,'نه دي ثبت شوي'),
     'اټکلي خالصه ګټه (AFN)',coalesce((margin-costs)::text,'معلومات نیمګړي دي'));
 elsif op='checkout' and qamvio_private.has_role('buyer') then
   token_id:=(data->>'token')::uuid;
   if token_id is null then raise exception 'Missing request ID'; end if;
   req:=jsonb_build_array(target,data->'items',data->'address',data->'note');
   perform pg_advisory_xact_lock(hashtextextended(uid::text||token_id::text,0));
   select request,receipt into previous,result from qamvio_private.checkout_receipts where buyer=uid and token=token_id;
   if found then
     if previous is distinct from req then raise exception 'Changed request'; end if;
     return result;
   end if;
   select jsonb_build_object('order_id',x.order_id,'order_no',x.order_no,'total',x.total) into strict result
   from public.qm_place_quoted_order(target,(data->>'address')::uuid,data->'items',data->>'note') x;
   -- Platform-funded loyalty tier, never debit the merchant wallet.
   if points>=policy.minimum_points and policy.loyalty_pct>0 then
     update public.orders set loyalty_pct=policy.loyalty_pct,discount=floor(subtotal::numeric*policy.loyalty_pct/100),
       total=total-floor(subtotal::numeric*policy.loyalty_pct/100)
       where id=(result->>'order_id')::uuid and buyer_id=uid and status='placed' returning discount into strict saving;
     update public.payments set amount=amount-saving where order_id=(result->>'order_id')::uuid and status='pending';
     if not found then raise exception 'Missing payment'; end if;
     update public.deliveries set cod_to_collect=cod_to_collect-saving where order_id=(result->>'order_id')::uuid and status='assigned';
     if not found then raise exception 'Missing delivery'; end if;
     result:=result||jsonb_build_object('total',(result->>'total')::bigint-saving,'discount',saving);
   end if;
   insert into qamvio_private.checkout_receipts values(uid,token_id,req,result);
   return result;
 elsif op='receipt' and qamvio_private.has_role('buyer') then
   perform pg_advisory_xact_lock(hashtextextended(uid::text||target::text,0));
   return coalesce((select receipt from qamvio_private.checkout_receipts where buyer=uid and token=target),'{}'::jsonb);
 elsif op='nearby' then
   select coalesce(jsonb_agg(x order by x.km),'[]') into result from (
    select s.id,s.name,s.district,h.opens,h.closes,h.prep,
      qamvio_private.shop_open(h.opens,h.closes,local_now::time) as available,
      6371*acos(least(1,greatest(-1,sin(radians(s.lat))*sin(radians((data->>'lat')::float8))+
      cos(radians(s.lat))*cos(radians((data->>'lat')::float8))*cos(radians(s.lng-(data->>'lng')::float8))))) km
    from public.shops s left join qamvio_private.hours h on h.shop=s.id
    where s.status='approved' and s.lat is not null and s.lng is not null and qamvio_private.public_shop(s.id)
    order by km limit 30) x;
   return result;
 elsif op='points' and qamvio_private.has_role('buyer') then
   return jsonb_build_object('امتیازونه',points,'د تخفیف حد',coalesce(policy.minimum_points::text,'—'),
   'اوسنی تخفیف ٪',case when points>=policy.minimum_points then policy.loyalty_pct else 0 end);
 elsif op='report' then
   if not exists(select from public.orders o where o.id=target and o.buyer_id=uid)
    and not exists(select from public.deliveries d where d.order_id=target and d.rider_id=uid and d.status in ('assigned','picked_up'))
    then raise exception 'Not your order'; end if;
   insert into qamvio_private.incidents(author,ticket,reason) values(uid,target,btrim(data->>'reason')) on conflict do nothing;
   return '{}'::jsonb;
 elsif op in ('seller','hours','reserved','summary') and qamvio_private.has_role('seller') and exists(select from public.shops where id=target and owner_id=uid) then
   if op='summary' then
     return (select jsonb_build_object('products',(select count(*) from public.products where shop_id=target and deleted_at is null),
       'orders',count(*),'open',count(*) filter(where status not in ('delivered','cancelled','refunded')),
       'sales',coalesce(sum(subtotal) filter(where status='delivered'),0)) from public.orders where shop_id=target);
   end if;
   if op='reserved' then return (select coalesce(sum(amount),0) from public.payouts where shop_id=target and status='requested'); end if;
   if op='hours' then
     insert into qamvio_private.hours values(target,(data->>'opens')::time,(data->>'closes')::time,(data->>'prep')::int)
      on conflict(shop) do update set opens=excluded.opens,closes=excluded.closes,prep=excluded.prep;
   end if;
   return (select jsonb_build_object('د کار وخت',coalesce((select to_char(opens,'HH24:MI')||' – '||to_char(closes,'HH24:MI')||' • '||prep||' دقیقې' from qamvio_private.hours where shop=target),'۲۴ ساعته'),
    'کم موجودي (۵ یا لږ)',(select count(*) from public.products where shop_id=target and deleted_at is null and stock_qty<=5),
    'نن بشپړ شوي',count(*) filter(where d.delivered_at>=midnight),
    'نن پلور (AFN)',coalesce(sum(o.subtotal) filter(where d.delivered_at>=midnight),0),
    'نن له کمېشن وروسته (AFN)',coalesce(sum(o.subtotal-o.commission_amount) filter(where d.delivered_at>=midnight),0),
    'دا میاشت پلور (AFN)',coalesce(sum(o.subtotal) filter(where d.delivered_at>=date_trunc('month',local_now) at time zone 'Asia/Kabul'),0),
    'دا کال پلور (AFN)',coalesce(sum(o.subtotal),0))
    from public.orders o join public.deliveries d on d.order_id=o.id where o.shop_id=target and o.status='delivered' and d.status='delivered'
    and d.delivered_at>=date_trunc('year',local_now) at time zone 'Asia/Kabul');
 elsif op='rider' and qamvio_private.has_role('rider') then
   return (select jsonb_build_object('نن د ډرېور عاید (AFN)',(select case when count(*)=count(f.rider_amount) then coalesce(sum(f.rider_amount),0)::text else 'نرخ نه و ټاکل شوی' end from public.deliveries d left join qamvio_private.fees f on f.ticket=d.order_id where d.rider_id=uid and d.status='delivered' and d.delivered_at>=midnight),'نن سپارنې',count(*) filter(where delivered_at>=midnight),
   'نن راټولې نغدې (AFN)',coalesce(sum(cod_collected) filter(where delivered_at>=midnight),0),
   'د تصفیې لپاره (AFN)',coalesce(sum(cod_collected) filter(where settlement_id is null),0))
   from public.deliveries where rider_id=uid and status='delivered');
 elsif op='route' and qamvio_private.has_role('rider') then
   return (select jsonb_build_object('lat',s.lat,'lng',s.lng,'order',o.id) from public.deliveries d join public.orders o on o.id=d.order_id join public.shops s on s.id=o.shop_id
   where d.id=target and d.rider_id=uid and d.status in ('assigned','picked_up'));
 elsif qamvio_private.is_admin() then
   if op='resolve' then
     update qamvio_private.incidents set resolved=now(),handled_by=uid where id=target and resolved is null;
     return '{}'::jsonb;
   elsif op='issues' then
     return (select coalesce(jsonb_agg(x),'[]') from (select i.id,o.order_no,i.reason,i.reported from qamvio_private.incidents i join public.orders o on o.id=i.ticket where i.resolved is null order by i.reported limit 100)x);
   elsif op='admin' then
     return (select jsonb_build_object('د ډرېور برخه ٪',coalesce(policy.rider_pct::text,'—'),'تخفیف ٪ / امتیازونه',coalesce(policy.loyalty_pct||' / '||policy.minimum_points,'—'),'پرانیستي شکایتونه',(select count(*) from qamvio_private.incidents where resolved is null),
     'له ۵ دقیقو راهیسې بې ځوابه',count(*) filter(where status='placed' and placed_at<now()-interval '5 minutes'),
     'تیار، بې ډرېوره',count(*) filter(where status='ready' and not exists(select from public.deliveries d where d.order_id=o.id and d.rider_id is not null)),
     'له یو ساعت زیات ځنډ',count(*) filter(where status in ('accepted','preparing','ready','out_for_delivery') and placed_at<now()-interval '1 hour'),
     'د تصفیې توپیرونه',(select count(*) from public.rider_cash_settlements where difference<>0))
     from public.orders o);
   elsif op='zones' then
     return (select coalesce(jsonb_object_agg(x.name,x.stats),'{}') from (select z.name||' • '||left(z.id::text,8) name,
       count(*)||' / '||coalesce(sum(o.total) filter(where o.status='delivered'),0)||' AFN' stats
       from public.delivery_zones z left join public.orders o on o.delivery_zone_id=z.id and o.placed_at>=midnight group by z.id,z.name)x);
   end if;
 end if;
 raise exception 'Operation not available';
end $$;
create function public.qm_market_ops(op text,target uuid default null,data jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$ select qamvio_private.market_ops(op,target,data) $$;
revoke all on function public.qm_market_ops(text,uuid,jsonb),qamvio_private.market_ops(text,uuid,jsonb) from public,anon;
grant execute on function public.qm_market_ops(text,uuid,jsonb),qamvio_private.market_ops(text,uuid,jsonb) to authenticated;
-- Only a revision marker crosses the realtime channel. Fetch details through authorized RPCs.
create table public.market_ticks(recipient uuid primary key references public.users on delete cascade, changed timestamptz not null);
alter table public.market_ticks enable row level security;
revoke all on public.market_ticks from anon,public,authenticated;
grant select on public.market_ticks to authenticated;
create policy own_tick on public.market_ticks for select to authenticated using(recipient=(select auth.uid()));
do $$ begin
 if exists(select from pg_publication where pubname='supabase_realtime' and not puballtables) then
   alter publication supabase_realtime add table public.market_ticks;
 end if;
end $$;
create function qamvio_private.market_tick() returns trigger language plpgsql security definer set search_path='' as $$
declare oid_ uuid;
begin
 if tg_table_name='orders' then oid_:=new.id; else oid_:=new.order_id; end if;
 insert into public.market_ticks(recipient,changed)
 select u,clock_timestamp() from (
   select distinct u from (
    select buyer_id u from public.orders where id=oid_
    union select s.owner_id from public.orders o join public.shops s on s.id=o.shop_id where o.id=oid_
    union select rider_id from public.deliveries where order_id=oid_
    union select r.user_id from public.orders o join public.riders r on r.zone_id=o.delivery_zone_id
      where o.id=oid_ and o.status='ready' and r.is_available and r.last_seen_at>=now()-interval '90 seconds'
    union select user_id from public.user_roles where role='admin'
   ) recipients where u is not null
 ) users_ order by 1 on conflict(recipient) do update set changed=excluded.changed;
 return new;
end $$;
revoke all on function qamvio_private.market_tick() from public,anon,authenticated;
create trigger order_tick after insert or update of status on public.orders for each row execute function qamvio_private.market_tick();
create trigger delivery_tick after insert or update of status,rider_id on public.deliveries for each row execute function qamvio_private.market_tick();
notify pgrst,'reload schema';
commit;
