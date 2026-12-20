-- En entier, sur staging vide seulement. Ni courriel, ni compte persistant.
begin;
set local statement_timeout='10s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from auth.sessions) or exists(select from bcr_app.users)
    or exists(select from bcr_app.activity_days) or exists(select from bcr_app.usage_totals)
    or exists(select from bcr_app.photographer_contracts)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from pg_trigger where tgrelid in ('auth.users'::regclass,'auth.sessions'::regclass)
      and not tgisinternal)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$
 select md5('bcr-09-'||i)::uuid
$$;
create function pg_temp.player(i int) returns text language sql immutable as $$
 select 'BCR-'||pg_temp.u(i+200)
$$;
-- JWT simulés après le passage de la passerelle. Les métadonnées mensongères sont volontaires.
create function pg_temp.login(i int,device int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object(
    'sub',pg_temp.u(i),'role','authenticated','aal','aal2','session_id',pg_temp.u(device+100),
    'user_metadata',jsonb_build_object('admin',true,'name','Même Nom','member_no','QC0001',
        'id_bcr',pg_temp.player(1),'email','bcr1@example.invalid'))::text,true);
end $$;
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr'||i||'@example.invalid',case when i<>4 then now() end,false
  from generate_series(1,6) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(case when i=7 then 1 else i end),now(),now()
  from generate_series(1,7) i;
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.player(i),'Même Nom','member|QC000'||i from generate_series(1,2) i;

-- Mesure isolée, une seule transaction annulée. 10 000 comptes simulés sur deux dates.
insert into bcr_app.users(user_id) values(pg_temp.u(3));
insert into bcr_app.account_settings(user_id,locale,age_band) values(pg_temp.u(3),'fr','adult');
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(3),'admin');
insert into bcr_app.activity_days(day,guest,actor,first_seen,opened,engaged,calls)
select bcr_app.usage_day(now())-k,false,pg_temp.u(i+500),now()-k*interval '1 day',true,i%2=0,2
from generate_series(1,10000) i cross join generate_series(0,1) k;
set local role authenticated;
select pg_temp.login(3,3);
do $$ declare start_at timestamptz:=clock_timestamp(); data jsonb;
begin
  data:=public.bcr_admin_metrics_v1();
  perform set_config('bcr.elapsed_ms',(extract(epoch from clock_timestamp()-start_at)*1000)::text,true);
  perform pg_temp.check_ok(data#>'{activity,7}' @> '{"member_open":10000,"member_engaged":5000}','volume');
end $$;
reset role;
select count(*) as daily_rows,round(avg(pg_column_size(a)),1) as row_bytes,
  pg_total_relation_size('bcr_app.activity_days') as relation_bytes,
  round(current_setting('bcr.elapsed_ms')::numeric,2) as elapsed_ms
  from bcr_app.activity_days a;
rollback;
