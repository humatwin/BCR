-- Retrait de 78 : faced de 73, bilans gardés effacés (tout se recalcule de l'archive). Une transaction.
set local search_path=pg_catalog;
do $$ begin if to_regclass('cron.job') is not null then perform cron.unschedule(jobname) from cron.job where jobname like '%-archive-adversaires'; end if; end $$;
create or replace function bcr_archive.faced(p_ids int[])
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
drop function bcr_archive.keep_faced(int,int);
drop function bcr_archive.faced_stamp(int);
drop function bcr_archive.faced_live(int[]);
drop table bcr_archive.faced_sums;
