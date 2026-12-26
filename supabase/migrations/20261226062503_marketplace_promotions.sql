-- Timed offers share the existing price guard and quoted checkout path.
alter table public.products add column offer_ends_at timestamptz;
grant select(offer_ends_at), update(offer_ends_at) on public.products to authenticated;
create index products_expiring on public.products(offer_ends_at) where offer_ends_at is not null;

create function qamvio_private.timed_offer() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.regular_price is null then
    new.offer_ends_at := null;
  elsif new.offer_ends_at is distinct from old.offer_ends_at then
    if old.regular_price is not null or new.offer_ends_at <= now()
       or new.offer_ends_at > now() + interval '7 days' then
      raise exception 'Invalid offer period';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function qamvio_private.timed_offer() from public,anon,authenticated;
create trigger timed_offer before update of price,regular_price,offer_ends_at
on public.products for each row execute function qamvio_private.timed_offer();

-- Reject checkout even between expiry and the next scheduled cleanup.
create function qamvio_private.check_offer_time() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists (select 1 from public.products p where p.id=new.product_id
      and p.offer_ends_at <= clock_timestamp()) then
    raise exception 'Price changed';
  end if;
  return new;
end;
$$;
revoke all on function qamvio_private.check_offer_time() from public,anon,authenticated;
create trigger check_offer_time before insert on public.order_items
for each row execute function qamvio_private.check_offer_time();

create function qamvio_private.restore_expired_prices() returns void
language sql set search_path='' as $$
  update public.products set price=regular_price, regular_price=null, offer_ends_at=null
  where offer_ends_at <= now() and regular_price is not null;
$$;
revoke all on function qamvio_private.restore_expired_prices() from public,anon,authenticated;
create extension if not exists pg_cron;
select cron.schedule('qamvio-expire-prices','* * * * *','select qamvio_private.restore_expired_prices()');

-- Non-cash points only. Recompute from paid deliveries so refunds reverse eligibility.
create table qamvio_private.invites (
  buyer uuid primary key references public.users(id) on delete cascade,
  code uuid unique not null default gen_random_uuid(),
  inviter uuid references public.users(id) on delete set null,
  joined_at timestamptz,
  check (buyer <> inviter)
);
alter table qamvio_private.invites enable row level security;
revoke all on qamvio_private.invites from public,anon,authenticated;
create index invites_by_inviter on qamvio_private.invites(inviter);
create function qamvio_private.buyer_rewards(p_code uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  me uuid := auth.uid();
  own_code uuid;
  sponsor uuid;
  purchases bigint;
  referrals bigint;
begin
  if me is null or not qamvio_private.has_role('buyer') then
    raise exception 'Buyer required';
  end if;
  insert into qamvio_private.invites(buyer) values(me) on conflict do nothing;
  select code,inviter into own_code,sponsor from qamvio_private.invites
    where buyer=me for update;
  if p_code is not null then
    if sponsor is not null or p_code=own_code or exists(
      select 1 from public.orders where buyer_id=me
    ) then raise exception 'Invite not eligible'; end if;
    select i.buyer into sponsor from qamvio_private.invites i
      join public.users u on u.id=i.buyer where i.code=p_code and u.is_active;
    if sponsor is null then raise exception 'Invite not eligible'; end if;
    update qamvio_private.invites set inviter=sponsor,joined_at=clock_timestamp() where buyer=me;
  end if;
  select count(*) into purchases from public.orders o where o.buyer_id=me and
    o.status='delivered' and o.payment_status='paid' and o.subtotal>0
    and not exists(select 1 from public.refunds r where r.order_id=o.id and r.status='processed');
  select count(*) into referrals from qamvio_private.invites i
    where i.inviter=me and exists(select 1 from public.orders o
      where o.buyer_id=i.buyer and o.placed_at>=i.joined_at and o.status='delivered'
      and o.payment_status='paid' and o.subtotal>0 and not exists(
        select 1 from public.refunds r where r.order_id=o.id and r.status='processed'));
  return jsonb_build_object('code',own_code,'orders',purchases,'referrals',referrals,
     'eligible',sponsor is null and not exists(select 1 from public.orders where buyer_id=me));
end;
$$;
create function public.qm_buyer_rewards(p_code uuid default null) returns jsonb
language sql security invoker set search_path='' as $$
  select qamvio_private.buyer_rewards(p_code);
$$;
revoke all on function public.qm_buyer_rewards(uuid),qamvio_private.buyer_rewards(uuid) from public,anon,authenticated;
grant execute on function public.qm_buyer_rewards(uuid),qamvio_private.buyer_rewards(uuid) to authenticated;
