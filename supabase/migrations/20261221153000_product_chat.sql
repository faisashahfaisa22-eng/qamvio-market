begin;
create table qamvio_private.chat_rooms (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products,
 buyer uuid not null references public.users,
 seller uuid not null references public.users,
 buyer_at timestamptz, seller_at timestamptz,
 unique(product_id,buyer,seller), check(buyer<>seller)
);
create index chat_by_buyer on qamvio_private.chat_rooms(buyer);
create index chat_by_seller on qamvio_private.chat_rooms(seller);
create table qamvio_private.chat_messages (
 id bigint generated always as identity primary key,
 room uuid not null references qamvio_private.chat_rooms,
 author uuid not null references public.users,
 body text not null check(length(body)<=2000),
 photo text unique, sent_at timestamptz not null default now(), seen boolean not null default false,
 check(body ~ '[^[:space:]]' or photo is not null)
);
create index chat_history on qamvio_private.chat_messages(room,id desc);
alter table qamvio_private.chat_rooms enable row level security;
alter table qamvio_private.chat_messages enable row level security;
revoke all on qamvio_private.chat_rooms,qamvio_private.chat_messages from public,anon,authenticated;

create function qamvio_private.chat_member(r uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select qamvio_private.active_user() and exists (
 select from qamvio_private.chat_rooms c join public.products p on p.id=c.product_id
 join public.shops s on s.id=p.shop_id and s.owner_id=c.seller
 where c.id=r and auth.uid() in (c.buyer,c.seller) and qamvio_private.public_shop(s.id))
$$;
revoke all on function qamvio_private.chat_member(uuid) from public,anon;
grant execute on function qamvio_private.chat_member(uuid) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('chat-pictures','chat-pictures',false,4194304,array['image/jpeg','image/png','image/webp']);
create policy chat_picture_insert on storage.objects for insert to authenticated
with check (case when bucket_id='chat-pictures' then
 split_part(name,'/',2)=auth.uid()::text and qamvio_private.chat_member(split_part(name,'/',1)::uuid)
 else false end);
create policy chat_picture_read on storage.objects for select to authenticated
using (case when bucket_id='chat-pictures' then qamvio_private.chat_member(split_part(name,'/',1)::uuid)
 else false end);

create function qamvio_private.product_chat(op text, target uuid, msg text, picture text, as_seller boolean, cursor_id bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 me uuid := auth.uid();
 c qamvio_private.chat_rooms;
 other_id uuid;
 result jsonb;
begin
 if me is null or not qamvio_private.active_user() then raise exception 'Unavailable'; end if;
 if op='open' then
   if not qamvio_private.public_product(target) then raise exception 'Unavailable'; end if;
   select s.owner_id into strict other_id from public.products p join public.shops s on p.shop_id=s.id where p.id=target;
   if me=other_id then raise exception 'Own shop'; end if;
   insert into qamvio_private.chat_rooms(product_id,buyer,seller) values(target,me,other_id)
   on conflict(product_id,buyer,seller) do nothing;
   select * into strict c from qamvio_private.chat_rooms where product_id=target and buyer=me and seller=other_id;
   return to_jsonb(c.id);
 end if;
 if op in ('inbox','badge') then
   if op='badge' then
     return to_jsonb(exists(select from qamvio_private.chat_rooms r join qamvio_private.chat_messages m on m.room=r.id
       where (case when as_seller then r.seller else r.buyer end)=me and not m.seen and m.author<>me and qamvio_private.chat_member(r.id)));
   end if;
   select coalesce(jsonb_agg(x order by x.last_id desc),'[]') into result from (
     select r.id,p.name,case when as_seller then coalesce(nullif(u.full_name,''),'مشتري') else s.name end as peer,
       m.id last_id, left(m.body,90) preview,
       exists(select from qamvio_private.chat_messages a where a.room=r.id and a.author<>me and not a.seen) unread
     from qamvio_private.chat_rooms r join public.products p on p.id=r.product_id
     join public.shops s on s.id=p.shop_id join public.users u on u.id=r.buyer
     cross join lateral (select id,body from qamvio_private.chat_messages where room=r.id order by id desc limit 1) m
     where (case when as_seller then r.seller else r.buyer end)=me and qamvio_private.chat_member(r.id)
   ) x;
   return result;
 end if;
 if not qamvio_private.chat_member(target) then raise exception 'Unavailable'; end if;
 select * into strict c from qamvio_private.chat_rooms where id=target for update;
 other_id:=case when me=c.buyer then c.seller else c.buyer end;
 if op='send' then
   if picture is not null and (not starts_with(picture,target::text||'/'||me::text||'/')
     or not exists(select from storage.objects where bucket_id='chat-pictures' and name=picture))
     then raise exception 'Invalid attachment'; end if;
   insert into qamvio_private.chat_messages(room,author,body,photo) values(target,me,btrim(msg),picture);
   insert into public.notifications(user_id,title,body) values(other_id,'QAMVIO','تاسو یو نوی پیغام لرئ');
   return 'true';
 elsif op='read' then
   update qamvio_private.chat_rooms set buyer_at=case when buyer=me then now() else buyer_at end,
     seller_at=case when seller=me then now() else seller_at end where id=target;
   update qamvio_private.chat_messages set seen=true where room=target and author<>me and not seen and id<=cursor_id;
 elsif op<>'older' or op is null then raise exception 'Unknown operation';
 end if;
 select jsonb_build_object('name',p.name,'price',p.price,
   'peer',case when me=c.buyer then s.name else coalesce(nullif(u.full_name,''),'مشتري') end,
   'image',(select url from public.product_images where product_id=p.id order by sort_order limit 1),
   'online',(case when me=c.buyer then c.seller_at else c.buyer_at end)>now()-interval '25 seconds',
   'messages',(select coalesce(jsonb_agg(x order by x.id desc),'[]') from (
     select id,author=me as mine,body,photo,sent_at,seen from qamvio_private.chat_messages
     where room=target and (op='read' or id<cursor_id) order by id desc limit 50) x))
 into result from public.products p join public.shops s on p.shop_id=s.id join public.users u on u.id=c.buyer where p.id=c.product_id;
 return result;
end $$;
create function public.qm_product_chat(op text,target uuid default null,msg text default '',picture text default null,as_seller boolean default false,cursor_id bigint default null)
returns jsonb language sql security invoker set search_path='' as $$
 select qamvio_private.product_chat(op,target,msg,picture,as_seller,cursor_id)
$$;
revoke all on function qamvio_private.product_chat(text,uuid,text,text,boolean,bigint),public.qm_product_chat(text,uuid,text,text,boolean,bigint) from public,anon;
grant execute on function qamvio_private.product_chat(text,uuid,text,text,boolean,bigint),public.qm_product_chat(text,uuid,text,text,boolean,bigint) to authenticated;
commit;
