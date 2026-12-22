-- Scale-readiness improvements that preserve the existing authorization rules.
-- Safe to apply repeatedly; production deployment remains gated on CI and review.

-- Cache auth.uid() once per statement in seller device-token RLS policies.
drop policy if exists seller_push_tokens_select_own on public.seller_push_tokens;
create policy seller_push_tokens_select_own
  on public.seller_push_tokens for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists seller_push_tokens_insert_own on public.seller_push_tokens;
create policy seller_push_tokens_insert_own
  on public.seller_push_tokens for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.shops s
      where s.id = seller_push_tokens.shop_id
        and s.owner_id = (select auth.uid())
        and s.status = 'approved'
    )
  );

drop policy if exists seller_push_tokens_update_own on public.seller_push_tokens;
create policy seller_push_tokens_update_own
  on public.seller_push_tokens for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.shops s
      where s.id = seller_push_tokens.shop_id
        and s.owner_id = (select auth.uid())
        and s.status = 'approved'
    )
  );

drop policy if exists seller_push_tokens_delete_own on public.seller_push_tokens;
create policy seller_push_tokens_delete_own
  on public.seller_push_tokens for delete to authenticated
  using (user_id = (select auth.uid()));

-- Cover foreign keys flagged by Supabase's performance advisor.
create index if not exists seller_push_tokens_shop_id_idx
  on public.seller_push_tokens(shop_id);
create index if not exists chat_messages_author_idx
  on qamvio_private.chat_messages(author);
create index if not exists delivery_otp_state_buyer_id_idx
  on qamvio_private.delivery_otp_state(buyer_id);
create index if not exists delivery_otp_state_rider_id_idx
  on qamvio_private.delivery_otp_state(rider_id);
create index if not exists rider_live_location_rider_id_idx
  on qamvio_private.rider_live_location(rider_id);
create index if not exists rider_requests_reviewed_by_idx
  on qamvio_private.rider_requests(reviewed_by);
create index if not exists rider_requests_zone_id_idx
  on qamvio_private.rider_requests(zone_id);
