-- A seller may start a promotion only from the actual previous price.
alter table public.products add column regular_price bigint
  check (regular_price is null or (price > 0 and price < regular_price));
grant select (regular_price), update (regular_price) on public.products to authenticated;
grant select (is_visible) on public.reviews to authenticated;

create function qamvio_private.guard_offer() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if new.regular_price is distinct from old.regular_price and new.regular_price is not null then
    if old.regular_price is not null or new.regular_price <> old.price then
      raise exception 'Offer must use the previous selling price';
    end if;
  elsif new.price is distinct from old.price and old.regular_price is not null then
    new.regular_price := null;
  end if;
  return new;
end;
$$;
revoke all on function qamvio_private.guard_offer() from public, anon, authenticated;
create trigger guard_offer before update of price, regular_price on public.products
for each row execute function qamvio_private.guard_offer();

-- A stale cart must not silently buy at a different price. Check in the
-- same transaction as the existing order RPC so a mismatch rolls it back.
create function public.qm_place_quoted_order(p_shop_id uuid, p_address_id uuid, p_items jsonb, p_note text default null)
returns table(order_id uuid, order_no text, subtotal bigint, delivery_fee bigint, total bigint, status text)
language plpgsql security invoker set search_path = '' as $$
declare placed record;
begin
  select * into strict placed from public.qm_place_order(p_shop_id,p_address_id,p_items,p_note);
  if exists (
    select 1 from jsonb_to_recordset(p_items) as x(product_id uuid, expected_price bigint)
    left join public.products p on p.id=x.product_id
    where p.id is null or p.price is distinct from x.expected_price
  ) then raise exception 'Price changed'; end if;
  return query select placed.order_id,placed.order_no,placed.subtotal,placed.delivery_fee,placed.total,placed.status;
end;
$$;
revoke all on function public.qm_place_quoted_order(uuid,uuid,jsonb,text) from public, anon, authenticated;
grant execute on function public.qm_place_quoted_order(uuid,uuid,jsonb,text) to authenticated;
notify pgrst, 'reload schema';
