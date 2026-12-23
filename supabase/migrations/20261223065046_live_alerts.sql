-- Notify only. Clients fetch the actual records through the authenticated API.
create policy guardian_read_updates on realtime.messages for select to authenticated
using (
  extension = 'broadcast' and
  (select realtime.topic()) in (
    'guardian:user:' || (select auth.uid())::text,
    'guardian:reports'
  )
);

create function guardian.notify_clients() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  target uuid;
  source uuid;
begin
  if tg_table_name = 'reports' then
    perform realtime.send('{}'::jsonb,'refresh','guardian:reports',true);
  else
    if tg_op = 'DELETE' then target := old.recipient;
    else target := new.recipient; end if;
    perform realtime.send('{}'::jsonb,'refresh','guardian:user:'||target::text,true);
    if tg_table_name = 'pairs' then
      if tg_op = 'DELETE' then source := old.owner;
      else source := new.owner; end if;
      perform realtime.send('{}'::jsonb,'refresh','guardian:user:'||source::text,true);
    end if;
  end if;
  return null;
exception when others then
  -- A notification failure must never roll back a durable SOS.
  raise warning 'Guardian broadcast unavailable (%)',sqlstate;
  return null;
end $$;
revoke all on function guardian.notify_clients() from public,anon,authenticated;

create trigger inbox_changed after insert on guardian.inbox
  for each row execute function guardian.notify_clients();
create trigger pairs_changed after insert or update or delete on guardian.pairs
  for each row execute function guardian.notify_clients();
create trigger reports_changed after insert on guardian.reports
  for each row execute function guardian.notify_clients();
