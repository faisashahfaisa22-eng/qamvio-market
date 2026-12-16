create table public.account_deletion_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  email text not null,
  app_name text not null check (app_name in ('buyer', 'seller')),
  source text not null check (source in ('in_app', 'web')),
  status text not null default 'pending'
    check (status in ('pending', 'verification_required', 'processing', 'completed', 'rejected')),
  requested_at timestamptz not null default now(),
  processed_at timestamptz,
  support_notes text
);

comment on table public.account_deletion_requests is
  'Private queue for QAMVIO account-deletion requests. No direct client access.';
comment on column public.account_deletion_requests.user_id is
  'Auth user UUID captured for in-app requests; deliberately has no FK so the request survives account deletion.';
comment on column public.account_deletion_requests.email is
  'Contact email supplied by the authenticated account or public request form.';

create unique index account_deletion_requests_one_open_per_app_email
  on public.account_deletion_requests (lower(email), app_name)
  where status in ('pending', 'verification_required', 'processing');

create index account_deletion_requests_status_requested_at_idx
  on public.account_deletion_requests (status, requested_at);

alter table public.account_deletion_requests enable row level security;
revoke all on table public.account_deletion_requests from anon, authenticated;
grant select, insert, update on table public.account_deletion_requests to service_role;
