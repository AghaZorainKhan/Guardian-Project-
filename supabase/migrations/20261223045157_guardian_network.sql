create schema guardian;
revoke all on schema guardian from public, anon, authenticated;
grant usage on schema guardian to service_role;
set local search_path=guardian,pg_catalog;

create table profiles (
 id uuid primary key references auth.users on delete cascade,
 name text not null, email text not null, device text, registration text
);
create table pairs (
 owner uuid references profiles on delete cascade,
 recipient uuid references profiles on delete cascade,
 selected boolean not null default false, primary key(owner,recipient), check(owner<>recipient)
);
create index followers on pairs(recipient);
create table invites (
 code uuid primary key default gen_random_uuid(), owner uuid not null references profiles on delete cascade,
 target text not null, expires bigint not null
);
create index invites_owner on invites(owner);
create table trips (
 token uuid primary key default gen_random_uuid(), writer uuid not null default gen_random_uuid(),
 owner uuid not null references profiles on delete cascade,
 destination text not null check(length(destination) between 1 and 64), due bigint not null,
 expires bigint not null, status text not null default 'active', seen bigint, lat float8, lon float8
);
create index trips_owner on trips(owner);
create table inbox (
 id uuid primary key default gen_random_uuid(), recipient uuid not null references profiles on delete cascade,
 name text not null, email text not null, created bigint not null, lat float8, lon float8
);
create index latest on inbox(recipient,created desc);
create table reports (
 id uuid primary key default gen_random_uuid(), area text not null check(length(area) between 1 and 64),
 category text not null check(category in ('Poor lighting','Road hazard','Harassment','Flooding')), created bigint not null
);
create index recent on reports(created desc);
create table limits (
 member uuid references profiles on delete cascade, action text, next_time bigint not null, primary key(member,action)
);
do $$ declare t text;
begin
 foreach t in array array['profiles','pairs','invites','trips','inbox','reports','limits'] loop
 execute format('alter table guardian.%I enable row level security',t);
 end loop;
end $$;
grant select,insert,update,delete on all tables in schema guardian to service_role;

-- The authenticated edge handler supplies identity independently of the client body.
create function public.guardian_api(op text,actor uuid,mail text,display_name text,payload jsonb)
returns jsonb language plpgsql security invoker set search_path=guardian,pg_catalog as $$
declare
 ts bigint := floor(extract(epoch from now()));
 outbox jsonb; result jsonb; wait_time int; other uuid;
 x float8; y float8; dest text; minutes int; target_mail text;
begin
 if op='watch' then
  select jsonb_build_object('destination',destination,'due',due,'seen',seen,'lat',lat,'lon',lon,'status',status)
    into strict result from trips where token=(payload->>'token')::uuid and expires>ts;
  return result;
 end if;
 if actor is null or nullif(mail,'') is null then raise exception 'Unauthorized'; end if;
 mail:=lower(mail);
 display_name:=coalesce(nullif(left(trim(display_name),60),''),'Guardian member');
 if op in ('profile','invite','accept','device','sos','report','start') then
  insert into profiles(id,name,email) values(actor,display_name,mail)
   on conflict(id) do update set name=excluded.name,email=excluded.email;
 end if;
 wait_time:=case op when 'invite' then 5 when 'start' then 3 when 'report' then 30 when 'sos' then 10 end;
 if wait_time is not null then
  insert into limits values(actor,op,ts+wait_time)
  on conflict(member,action) do update set next_time=excluded.next_time where limits.next_time<=ts;
  if not found then raise exception 'Try later'; end if;
 end if;
 if op='update' or (op='sos' and payload->>'lat' is not null) then
  x:=(payload->>'lat')::float8; y:=(payload->>'lon')::float8;
  if x is null or y is null or abs(x)>90 or abs(y)>180 then raise exception 'Invalid GPS'; end if;
 end if;
 case op
 when 'profile' then return jsonb_build_object('name',display_name);
 when 'device' then
  if coalesce(payload->>'registration','') !~ '^[A-Za-z0-9_-]{12,128}$' or
     length(payload->>'device') not between 1 and 4096 then raise exception 'Invalid device'; end if;
  update profiles set device=payload->>'device',
    registration=case when payload->>'device' is not null then payload->>'registration' end
    where id=actor and (registration=payload->>'registration' or
      (payload->'refresh'='false'::jsonb and payload->>'device' is not null));
  if not found then raise exception 'Registration changed'; end if;
 when 'invite' then
  target_mail:=lower(trim(payload->>'email'));
  if target_mail=mail or length(target_mail)>254 or target_mail !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
   then raise exception 'Invalid email'; end if;
  insert into invites(owner,target,expires) values(actor,target_mail,ts+86400)
   returning jsonb_build_object('code',code) into result;
  return result;
 when 'accept' then
  delete from invites where code=(payload->>'code')::uuid and expires>ts and target=mail and owner<>actor
   returning owner into strict other;
  insert into pairs(owner,recipient) values(other,actor) on conflict do nothing;
 when 'circle' then
  return jsonb_build_object('contacts',coalesce((select jsonb_agg(jsonb_build_object(
   'id',p.id,'name',p.name,'email',p.email,'selected',a.selected))
   from pairs a join profiles p on p.id=a.recipient where owner=actor),'[]'),
   'following',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'email',p.email))
   from pairs a join profiles p on p.id=a.owner where recipient=actor),'[]'));
 when 'select' then
  update pairs set selected=(payload->>'selected')::boolean where owner=actor and recipient=(payload->>'id')::uuid;
  if not found then raise exception 'No such pair'; end if;
 when 'remove' then
  other:=(payload->>'id')::uuid;
  if payload->>'leave'='true' then delete from pairs where owner=other and recipient=actor;
  else delete from pairs where owner=actor and recipient=other; end if;
 when 'sos' then
  if jsonb_array_length(payload->'ids')>20 then raise exception 'Too many'; end if;
  with sent as (
   insert into inbox(recipient,name,email,created,lat,lon)
    select recipient,display_name,mail,ts,x,y from pairs where owner=actor and selected
    and recipient in (select value::uuid from jsonb_array_elements_text(payload->'ids'))
    returning recipient,id
  ) select jsonb_agg(jsonb_build_object('device',p.device,'alert',s.id)) into outbox
    from sent s join profiles p on p.id=s.recipient;
  if outbox is null then raise exception 'No selected recipient'; end if;
  return jsonb_build_object('outbox',outbox);
 when 'inbox' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(i) from
   (select id,name,email,created,lat,lon from inbox where recipient=actor and created>ts-3600 order by created desc limit 30)i),'[]'));
 when 'start' then
  minutes:=(payload->>'minutes')::int;
  if minutes not between 1 and 360 then raise exception 'Invalid duration'; end if;
  insert into trips(owner,destination,due,expires) values(actor,trim(payload->>'destination'),ts+60*minutes,ts+60*minutes+1800)
   returning jsonb_build_object('token',token,'writer',writer,'due',due) into result;
  return result;
 when 'finish','update' then
  if op='finish' and coalesce(payload->>'status','') not in ('arrived','stopped') then raise exception 'Invalid status'; end if;
  update trips set lat=x,lon=y,seen=case when op='update' then ts end,
   status=case when op='finish' then payload->>'status' else status end,
   expires=case when op='finish' then ts+900 else expires end
   where owner=actor and token=(payload->>'token')::uuid and writer=(payload->>'writer')::uuid
   and status='active' and expires>ts;
  if not found then raise exception 'Unavailable'; end if;
 when 'report' then
  insert into reports(area,category,created) values(trim(payload->>'area'),payload->>'category',ts);
 when 'feed' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(r) from
   (select * from reports where created>ts-86400 order by created desc limit 50)r),'[]'));
 else raise exception 'Unknown operation';
 end case;
 return '{}'::jsonb;
end $$;
revoke all on function public.guardian_api from public,anon,authenticated;
grant execute on function public.guardian_api to service_role;
