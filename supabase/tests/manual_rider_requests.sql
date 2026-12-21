begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(1);
do $test$
declare
  applicant uuid := gen_random_uuid();
  reviewer uuid := gen_random_uuid();
  zone uuid := gen_random_uuid();
  req uuid;
  old_req uuid;
begin
  insert into auth.users(id,email,email_confirmed_at) values
    (applicant,applicant::text||'@example.invalid',now()),(reviewer,reviewer::text||'@example.invalid',now());
  insert into public.user_roles(user_id,role) values(reviewer,'admin');
  insert into public.delivery_zones(id,name,province,district) values(zone,'Test','CI',zone::text);
  if has_function_privilege('anon','public.qm_admin_rider_requests(uuid,boolean)','execute')
    or has_table_privilege('authenticated','qamvio_private.rider_requests','select,update,insert,delete')
    then raise exception 'Excessive privileges'; end if;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',applicant::text,true);
  if public.qm_rider_application('+93700000000',zone)->>'status' is distinct from 'pending'
    then raise exception 'Submission failed'; end if;
  begin
    perform public.qm_admin_rider_requests();
    raise exception 'Applicant can list requests';
  exception when raise_exception then
    if sqlerrm <> 'Administrator permission required' then raise; end if;
  end;
  perform set_config('request.jwt.claim.sub',reviewer::text,true);
  old_req := (public.qm_admin_rider_requests()->0->>'id')::uuid;
  perform public.qm_admin_rider_requests(old_req,false);
  perform set_config('request.jwt.claim.sub',applicant::text,true);
  if public.qm_rider_application()->>'status' is distinct from 'denied' or qamvio_private.has_role('rider')
    then raise exception 'Denial failed'; end if;
  perform public.qm_rider_application('+93700000001',zone);
  perform set_config('request.jwt.claim.sub',reviewer::text,true);
  req := (public.qm_admin_rider_requests()->0->>'id')::uuid;
  if old_req=req then raise exception 'Reused request id'; end if;
  perform public.qm_admin_rider_requests(req,true);
  begin
    perform public.qm_admin_rider_requests(req,false);
    raise exception 'Replayed decision';
  exception when raise_exception then
    if sqlerrm <> 'Request already reviewed' then raise; end if;
  end;
  perform set_config('request.jwt.claim.sub',applicant::text,true);
  perform public.qm_rider_get_presence();
  reset role;
  if not exists(select from public.riders where user_id=applicant and zone_id=zone and not is_available)
    or exists(select from auth.users where id=applicant and phone_confirmed_at is not null)
    or not exists(select from public.admin_audit_logs where entity_id=req and actor_id=reviewer)
    then raise exception 'Profile, audit or verification mismatch'; end if;
end;
$test$;
select extensions.pass('Manual rider review without SMS, rejection, resubmission, authorization and activation');
select * from extensions.finish();
rollback;
