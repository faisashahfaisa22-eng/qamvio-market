-- QAMVIO SELLER Firebase Cloud Messaging support.
-- Device tokens are private and are written through authenticated, RLS-protected RPCs.

create extension if not exists pg_net with schema extensions;

create table if not exists public.seller_push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  shop_id uuid not null references public.shops(id) on delete cascade,
  fcm_token text not null,
  platform text not null default 'android',
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  constraint seller_push_tokens_platform_check check (platform = 'android'),
  constraint seller_push_tokens_user_token_unique unique (user_id, fcm_token)
);

create index if not exists seller_push_tokens_user_id_idx
  on public.seller_push_tokens(user_id);

alter table public.seller_push_tokens enable row level security;
revoke all on table public.seller_push_tokens from public, anon, authenticated;
grant select, insert, update, delete on table public.seller_push_tokens to authenticated;
grant all on table public.seller_push_tokens to service_role;

drop policy if exists seller_push_tokens_select_own on public.seller_push_tokens;
create policy seller_push_tokens_select_own
  on public.seller_push_tokens for select to authenticated
  using (user_id = auth.uid());

drop policy if exists seller_push_tokens_insert_own on public.seller_push_tokens;
create policy seller_push_tokens_insert_own
  on public.seller_push_tokens for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.shops s
      where s.id = shop_id
        and s.owner_id = auth.uid()
        and s.status = 'approved'
    )
  );

drop policy if exists seller_push_tokens_update_own on public.seller_push_tokens;
create policy seller_push_tokens_update_own
  on public.seller_push_tokens for update to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.shops s
      where s.id = shop_id
        and s.owner_id = auth.uid()
        and s.status = 'approved'
    )
  );

drop policy if exists seller_push_tokens_delete_own on public.seller_push_tokens;
create policy seller_push_tokens_delete_own
  on public.seller_push_tokens for delete to authenticated
  using (user_id = auth.uid());

create or replace function public.qm_register_seller_push_token(
  p_shop_id uuid,
  p_fcm_token text
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_token text := btrim(coalesce(p_fcm_token, ''));
begin
  if v_user_id is null or not qamvio_private.active_user() then
    raise exception 'Active seller account required';
  end if;

  if p_shop_id is null or length(v_token) < 20 or length(v_token) > 4096 then
    raise exception 'A valid shop and Firebase device token are required';
  end if;

  insert into public.seller_push_tokens (
    user_id, shop_id, fcm_token, platform, last_seen_at
  )
  values (
    v_user_id, p_shop_id, v_token, 'android', now()
  )
  on conflict (user_id, fcm_token)
  do update set
    shop_id = excluded.shop_id,
    platform = excluded.platform,
    last_seen_at = now();
end;
$$;

revoke all on function public.qm_register_seller_push_token(uuid, text)
  from public, anon;
grant execute on function public.qm_register_seller_push_token(uuid, text)
  to authenticated;

create or replace function public.qm_unregister_seller_push_token(
  p_fcm_token text
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_token text := btrim(coalesce(p_fcm_token, ''));
begin
  if v_user_id is null or v_token = '' then
    return;
  end if;

  delete from public.seller_push_tokens
  where user_id = v_user_id
    and fcm_token = v_token;
end;
$$;

revoke all on function public.qm_unregister_seller_push_token(text)
  from public, anon;
grant execute on function public.qm_unregister_seller_push_token(text)
  to authenticated;

do $$
begin
  if not exists (
    select 1 from vault.decrypted_secrets
    where name = 'qamvio_push_webhook_secret'
  ) then
    perform vault.create_secret(
      gen_random_uuid()::text || gen_random_uuid()::text,
      'qamvio_push_webhook_secret',
      'Authenticates the private database-to-FCM Edge Function webhook'
    );
  end if;
end;
$$;

create or replace function public.internal_get_seller_push_secrets()
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'webhook_secret', (
      select decrypted_secret
      from vault.decrypted_secrets
      where name = 'qamvio_push_webhook_secret'
      limit 1
    ),
    'firebase_service_account_json', (
      select decrypted_secret
      from vault.decrypted_secrets
      where name = 'qamvio_firebase_service_account_json'
      limit 1
    )
  );
$$;

revoke all on function public.internal_get_seller_push_secrets()
  from public, anon, authenticated;
grant execute on function public.internal_get_seller_push_secrets()
  to service_role;

drop function if exists public.qm_internal_get_push_secrets();

create or replace function public.dispatch_seller_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_webhook_secret text;
begin
  if new.title <> 'New order received' then
    return new;
  end if;

  if not exists (
    select 1 from vault.decrypted_secrets
    where name = 'qamvio_firebase_service_account_json'
  ) then
    raise warning 'QAMVIO Firebase service account is not configured; keeping this notification in-app only';
    return new;
  end if;

  select decrypted_secret
  into v_webhook_secret
  from vault.decrypted_secrets
  where name = 'qamvio_push_webhook_secret'
  limit 1;

  if v_webhook_secret is null then
    raise warning 'QAMVIO push webhook secret is not configured; notification remains in-app only';
    return new;
  end if;

  perform net.http_post(
    url := 'https://ozdjkgcyttdykdxlcfym.supabase.co/functions/v1/send-seller-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-qamvio-push-secret', v_webhook_secret
    ),
    body := jsonb_build_object(
      'type', 'INSERT',
      'table', 'notifications',
      'schema', 'public',
      'record', jsonb_build_object(
        'id', new.id,
        'user_id', new.user_id,
        'title', new.title,
        'body', new.body,
        'created_at', new.created_at
      ),
      'old_record', null
    )
  );

  return new;
end;
$$;

revoke all on function public.dispatch_seller_push()
  from public, anon, authenticated;

drop trigger if exists qm_dispatch_seller_push_after_insert
  on public.notifications;
drop function if exists public.qm_dispatch_seller_push();

create trigger qm_dispatch_seller_push_after_insert
after insert on public.notifications
for each row
execute function public.dispatch_seller_push();
