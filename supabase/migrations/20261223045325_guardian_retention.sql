create extension if not exists pg_cron;
select cron.schedule('guardian-expiry','*/15 * * * *',$job$
delete from guardian.invites where expires<=extract(epoch from now());
delete from guardian.trips where expires<=extract(epoch from now());
delete from guardian.inbox where created<=extract(epoch from now())-3600;
delete from guardian.reports where created<=extract(epoch from now())-86400;
delete from guardian.limits where next_time<=extract(epoch from now());
$job$);
