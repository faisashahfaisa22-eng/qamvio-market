-- Contact numbers are self-reported. Never modify auth identities or verified phones.
create table qamvio_private.rider_requests (
  applicant uuid primary key references public.users(id) on delete cascade,
  request_id uuid not null unique default gen_random_uuid(),
  email text not null,
  phone text not null check (phone ~ '^[+]937[0-9]{8}$'),
  zone_id uuid not null references public.delivery_zones(id),
  status text not null default 'pending' check(status in ('pending','approved','denied')),
  submitted_at timestamptz not null default now(),
  reviewed_by uuid references public.users(id),
  reviewed_at timestamptz
);
alter table qamvio_private.rider_requests enable row level security;
revoke all on qamvio_private.rider_requests from public,anon,authenticated;

create function qamvio_private.rider_application(p_phone text, p_zone uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  uid uuid := auth.uid();
  mail text;
  req qamvio_private.rider_requests%rowtype;
begin
  if uid is null or not qamvio_private.active_user() then raise exception 'Active account required'; end if;
  select email into mail from auth.users where id=uid and email_confirmed_at is not null;
  if nullif(mail,'') is null then raise exception 'Confirm email first'; end if;
  if p_phone is not null or p_zone is not null then
    perform 1 from public.users where id=uid for update;
    if exists(select from public.riders where user_id=uid) and qamvio_private.has_role('rider')
      then raise exception 'Already a rider'; end if;
    if p_phone is null or p_phone !~ '^[+]937[0-9]{8}$' or
      not exists(select from public.delivery_zones where id=p_zone and is_active)
      then raise exception 'Invalid phone or zone'; end if;
    insert into qamvio_private.rider_requests as rr(applicant,email,phone,zone_id)
      values(uid,mail,p_phone,p_zone)
      on conflict(applicant) do update set request_id=gen_random_uuid(),
        email=excluded.email,phone=excluded.phone,zone_id=excluded.zone_id,
        status='pending',submitted_at=now(),reviewed_by=null,reviewed_at=null
      where rr.status <> 'pending';
  end if;
  select * into req from qamvio_private.rider_requests where applicant=uid;
  return jsonb_build_object('status',coalesce(req.status,'new'),'phone',req.phone,
    'email',mail,'zone_id',req.zone_id,'zones',coalesce((
      select jsonb_agg(jsonb_build_object('id',id,'name',name) order by name)
      from public.delivery_zones where is_active),'[]'::jsonb));
end;
$$;

create function qamvio_private.admin_rider_requests(p_request uuid,p_approve boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  req qamvio_private.rider_requests%rowtype;
  decision text;
begin
  if auth.uid() is null or not qamvio_private.is_admin() then
    raise exception 'Administrator permission required';
  end if;
  if p_request is not null or p_approve is not null then
    if p_approve is null then raise exception 'Decision required'; end if;
    select * into req from qamvio_private.rider_requests where request_id=p_request;
    if not found or req.applicant=auth.uid() then raise exception 'Independent review required'; end if;
    perform 1 from public.users where id=req.applicant for update;
    select * into req from qamvio_private.rider_requests
      where request_id=p_request and status='pending' for update;
    if not found then raise exception 'Request already reviewed'; end if;
    if p_approve then
      if not exists(select from auth.users a join public.users u on u.id=a.id
        where a.id=req.applicant and u.is_active and a.email=req.email and a.email_confirmed_at is not null)
        or not exists(select from public.delivery_zones where id=req.zone_id and is_active)
        then raise exception 'Invalid applicant or zone'; end if;
      if exists(select from public.deliveries where rider_id=req.applicant and status in ('assigned','picked_up'))
        or (exists(select from public.riders where user_id=req.applicant) and
          exists(select from public.user_roles where user_id=req.applicant and role='rider'))
        then raise exception 'Rider already active'; end if;
      insert into public.user_roles(user_id,role) values(req.applicant,'rider')
        on conflict(user_id,role) do nothing;
      insert into public.riders(user_id,zone_id,is_available)
        values(req.applicant,req.zone_id,false)
        on conflict(user_id) do update set zone_id=excluded.zone_id,is_available=false,last_seen_at=null;
    end if;
    decision := case when p_approve then 'approved' else 'denied' end;
    update qamvio_private.rider_requests set status=decision,reviewed_by=auth.uid(),reviewed_at=now()
      where request_id=p_request;
    perform qamvio_private.write_admin_audit('rider_request_'||decision,'rider_requests',p_request,
      jsonb_build_object('status','pending'),jsonb_build_object('status',decision,'applicant',req.applicant,'zone',req.zone_id));
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',r.request_id,'email',r.email,
    'phone',r.phone,'zone',z.name,'self',r.applicant=auth.uid()) order by r.submitted_at)
    from qamvio_private.rider_requests r join public.delivery_zones z on z.id=r.zone_id
    where r.status='pending'),'[]'::jsonb);
end;
$$;

create function public.qm_rider_application(p_phone text default null,p_zone uuid default null)
returns jsonb language sql security invoker set search_path='' as $$
  select qamvio_private.rider_application(p_phone,p_zone);
$$;
revoke all on function qamvio_private.rider_application(text,uuid),public.qm_rider_application(text,uuid) from public,anon,authenticated;
grant execute on function qamvio_private.rider_application(text,uuid),public.qm_rider_application(text,uuid) to authenticated;

create function public.qm_admin_rider_requests(p_request uuid default null,p_approve boolean default null)
returns jsonb language sql security invoker set search_path='' as $$
  select qamvio_private.admin_rider_requests(p_request,p_approve);
$$;
revoke all on function qamvio_private.admin_rider_requests(uuid,boolean),public.qm_admin_rider_requests(uuid,boolean) from public,anon,authenticated;
grant execute on function qamvio_private.admin_rider_requests(uuid,boolean),public.qm_admin_rider_requests(uuid,boolean) to authenticated;
