begin;
create table if not exists bcr_sync.console_devices (
 fingerprint text primary key check(fingerprint ~ '^[0-9a-f]{64}$'),
 expires_at timestamptz not null
);
alter table bcr_sync.console_devices enable row level security;
revoke all on bcr_sync.console_devices from public,anon,authenticated;
create or replace function public.bcr_console(device_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
begin
 if length(device_key) is distinct from 64 or not exists(
 select 1 from bcr_sync.console_devices where fingerprint=encode(sha256(convert_to(device_key,'UTF8')),'hex')
 and expires_at>now()) then raise insufficient_privilege using message='Device not paired'; end if;
 return jsonb_build_object(
 'time',now(),'today',(now() at time zone 'America/Toronto')::date,
 'abc',(select coalesce(jsonb_agg(to_jsonb(a)-'search_key'), '[]') from bcr_sync.current_abc a),
 'ca',(select coalesce(jsonb_agg(to_jsonb(t)-'search_key'),'[]') from bcr_sync.current_tournaments t),
 'runs',(select jsonb_agg(r order by id desc) from (select id,src,at_utc,state,n,version_id,reason from bcr_sync.runs order by id desc limit 80) r),
 'versions',(select jsonb_agg(v) from bcr_sync.current_versions v),
 'jobs',(select jsonb_agg(j) from (select jobname,schedule,active from cron.job where jobname in ('bcr-ca-calendar','bcr-qc-abc')) j),
 'cron',(select jsonb_agg(c) from (select j.jobname,d.start_time,d.status from cron.job_run_details d join cron.job j using(jobid)
 where j.jobname in ('bcr-ca-calendar','bcr-qc-abc') order by d.start_time desc limit 30) c));
end $$;
revoke all on function public.bcr_console(text) from public,anon,authenticated;
grant execute on function public.bcr_console(text) to anon;
notify pgrst,'reload schema';
commit;