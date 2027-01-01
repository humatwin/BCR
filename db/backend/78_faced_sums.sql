-- 78 • Bilans par adversaire gardés d'avance pour les fiches très chargées : la liste et le duel ne relisent plus toutes leurs journées.
-- Une fiche de 40 journées et plus. Le bilan gardé ne sert que s'il couvre exactement les journées d'aujourd'hui, sinon calcul direct.
-- Rien n'est arrondi ni perdu : faced rend les mêmes lignes. Après 77. Retrait : db/rollback/78_faced_sums.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if to_regprocedure('bcr_archive.recent_seats(text)') is null then raise exception '77 doit être installée avant 78' using errcode='55000'; end if;
  if to_regclass('bcr_archive.faced_sums') is not null then raise exception '78 est déjà installée' using errcode='55000'; end if;
end $$;
-- kinds : 1 simple, 2 même équipe (les deux s'ajoutent).
create table bcr_archive.faced_sums (
  person int primary key references bcr_archive.people, days int not null, read_at timestamptz not null,
  others int[] not null, kinds smallint[] not null, matches smallint[] not null, wins smallint[] not null, last_days date[] not null
);
alter table bcr_archive.faced_sums enable row level security;
revoke all on bcr_archive.faced_sums from public,anon,authenticated,service_role;

create function bcr_archive.faced_live(p_ids int[])
returns table(person int,singles boolean,together boolean,matches int,wins int,last_day date)
language sql stable set search_path=pg_catalog as $$
 with dd as materialized (select distinct x.id,s.person from bcr_archive.presence s cross join lateral unnest(s.days) x(id) where s.person=any(p_ids)),
 -- Chaque journée est décompressée une seule fois.
 j as materialized (select d.id,d.day,d.data::jsonb j from bcr_archive.days d where d.id in(select id from dd)),
 l as materialized (select id,day,j->'p' p,j->>'g' g,j->>'x' x from j),
 k as materialized (
  select l.day,substr(l.g,z.i::int,1) g,dd.person me,z.p,jsonb_array_length(z.p) c
  from dd join l using(id) cross join lateral jsonb_array_elements(l.p) with ordinality z(p,i)
  where z.p @> to_jsonb(dd.person) and substr(l.g,z.i::int,1)<>'-' and substr(l.x,z.i::int,1)='0' and jsonb_array_length(z.p) in(2,4)),
 s as (select k.*,(select min(n) from jsonb_array_elements(k.p) with ordinality u(v,n) where v=to_jsonb(k.me)) seat from k)
 select o.v::int,s.c=2,(o.n*2<=s.c)=(s.seat*2<=s.c),count(*)::int,count(*) filter(where (s.g='A')=(s.seat*2<=s.c))::int,max(s.day)
 from s cross join lateral jsonb_array_elements(s.p) with ordinality o(v,n) where o.n<>s.seat group by 1,2,3
$$;
create function bcr_archive.faced_stamp(p_person int) returns table(n int,read_at timestamptz)
language sql stable set search_path=pg_catalog as $$
 select count(*)::int,max(d.read_at) from bcr_archive.presence s cross join lateral unnest(s.days) x(id) join bcr_archive.days d on d.id=x.id where s.person=p_person
$$;
create or replace function bcr_archive.faced(p_ids int[])
returns table(person int,singles boolean,together boolean,matches int,wins int,last_day date)
language sql stable set search_path=pg_catalog as $$
 with kept as materialized (select f.* from bcr_archive.faced_sums f cross join lateral bcr_archive.faced_stamp(f.person) t where f.person=any(p_ids) and t.n=f.days and t.read_at=f.read_at),
 r as (
  select u.o,(u.k&1)=1 s,(u.k&2)=2 t,u.m::int m,u.w::int w,u.l from kept f cross join lateral unnest(f.others,f.kinds,f.matches,f.wins,f.last_days) u(o,k,m,w,l)
  union all select l.* from bcr_archive.faced_live(array(select v from unnest(p_ids) v where v not in(select k.person from kept k))) l)
 select r.o,r.s,r.t,sum(r.m)::int,sum(r.w)::int,max(r.l) from r group by 1,2,3
$$;
-- Bilans absents ou dépassés, les fiches les plus chargées d'abord, par lots : une journée n'est lue qu'une fois par lot.
-- Pas de nouveau lot après p_seconds. Renvoie le nombre de bilans écrits.
create function bcr_archive.keep_faced(p_seconds int default 30,p_lot int default 150) returns int
language plpgsql set search_path=pg_catalog set enable_nestloop=off as $$
declare c int:=0; k int; begin
 create temporary table if not exists faced_who(person int primary key,n int,read_at timestamptz) on commit drop;
 loop
  truncate pg_temp.faced_who;
  insert into pg_temp.faced_who
   select t.person,t.n,t.read_at from (select s.person,count(*)::int n,max(d.read_at) read_at from bcr_archive.presence s cross join lateral unnest(s.days) x(id)
     join bcr_archive.days d on d.id=x.id where cardinality(s.days)>=40 group by s.person) t
   left join bcr_archive.faced_sums f using(person) where (f.days,f.read_at) is distinct from (t.n,t.read_at) order by t.n desc,t.person limit p_lot;
  get diagnostics k=row_count;
  exit when k=0;
  analyze pg_temp.faced_who;
  insert into bcr_archive.faced_sums
  with j as materialized (select d.id,d.day,d.data::jsonb j from bcr_archive.days d where d.id in(select unnest(s.days) from bcr_archive.presence s join pg_temp.faced_who w using(person))),
  l as materialized (select id,day,j->'p' p,j->>'g' g,j->>'x' x from j),
  m as materialized (select l.id,l.day,z.i,z.p,jsonb_array_length(z.p) c,substr(l.g,z.i::int,1) g from l cross join lateral jsonb_array_elements(l.p) with ordinality z(p,i)
   where substr(l.g,z.i::int,1)<>'-' and substr(l.x,z.i::int,1)='0' and jsonb_array_length(z.p) in(2,4)),
  e as materialized (select m.id,m.i,m.day,m.c,m.g,u.v::int person,u.n from m cross join lateral jsonb_array_elements(m.p) with ordinality u(v,n)),
  s as materialized (select e.id,e.i,e.day,e.c,e.g,e.person,min(e.n) seat from e where e.person in(select person from pg_temp.faced_who) group by 1,2,3,4,5,6),
  t as (select s.person,o.person other,((s.c=2)::int+2*((o.n*2<=s.c)=(s.seat*2<=s.c))::int)::smallint k,count(*)::smallint m,(count(*) filter(where (s.g='A')=(s.seat*2<=s.c)))::smallint w,max(s.day) d
   from s join e o on o.id=s.id and o.i=s.i where o.n<>s.seat group by 1,2,3),
  a as (select t.person,array_agg(other order by other,t.k) others,array_agg(t.k order by other,t.k) kinds,array_agg(m order by other,t.k) matches,array_agg(w order by other,t.k) wins,array_agg(d order by other,t.k) last_days from t group by 1)
  select w.person,w.n,w.read_at,coalesce(a.others,'{}'),coalesce(a.kinds,'{}'),coalesce(a.matches,'{}'),coalesce(a.wins,'{}'),coalesce(a.last_days,'{}') from pg_temp.faced_who w left join a using(person)
  on conflict(person) do update set (days,read_at,others,kinds,matches,wins,last_days)=(excluded.days,excluded.read_at,excluded.others,excluded.kinds,excluded.matches,excluded.wins,excluded.last_days);
  c:=c+k;
  exit when clock_timestamp()>now()+make_interval(secs=>p_seconds);
 end loop;
 return c;
end $$;
revoke all on all functions in schema bcr_archive from public,anon,authenticated,service_role;
-- Chaque nuit, à la suite du rangement. Un tournoi lu depuis est calculé directement d'ici là.
do $$ declare j text; begin
 if to_regclass('cron.job') is null then return; end if;
 select replace(jobname,'compactage','adversaires') into j from cron.job where jobname like '%-archive-compactage';
 if j is not null then perform cron.schedule(j,'30 9 * * *','select bcr_archive.keep_faced(100)'); end if;
end $$;
