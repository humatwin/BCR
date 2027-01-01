-- Retrait de 73. L'archive reste entière ; matches_of reprend le corps de 71.
do $$ begin if to_regprocedure('public.bcr_history_v1(text,integer)') is null then raise exception '73 n''est pas installée' using errcode='55000'; end if; end $$;
drop function public.bcr_head_to_head_v2(text,text,boolean,integer,integer);
drop function public.bcr_history_v1(text,integer);
drop function bcr_archive.match_cards(int[],int[],int[]);
drop function bcr_archive.person_cards(int[]);
drop function bcr_archive.faced(int[]);
create or replace function bcr_archive.matches_of(p_ids int[],p_with int[] default null)
returns table(tid uuid,day date,ref text,seat int,side text,won boolean,other int,together boolean,people int[],detail jsonb)
language sql stable set search_path=pg_catalog as $$
 with dd as materialized (
  select distinct x.id,s.person from bcr_archive.presence s cross join lateral unnest(s.days) x(id) where s.person=any(p_ids)
   and (p_with is null or x.id in (select y.id from bcr_archive.presence w cross join lateral unnest(w.days) y(id) where w.person=any(p_with)))),
 k as materialized (
  select dd.id,dd.person,z.i,array(select v::int from jsonb_array_elements(z.p) with ordinality u(v,n) order by n) people
  from dd join bcr_archive.days d on d.id=dd.id cross join lateral jsonb_array_elements(d.data::jsonb->'p') with ordinality z(p,i) where z.p @> to_jsonb(dd.person)),
 j as (
  select k.*,array_position(k.people,k.person) seat,o.other from k
  left join lateral (select min(n)::int other from unnest(k.people) with ordinality u(v,n) where v=any(p_with)) o on true
  where p_with is null or o.other is not null),
 -- Une seule ouverture par journée et par personne, pas une par match.
 m as materialized (select u.id,u.person,z.* from (select distinct j.id,j.person from j) u cross join lateral bcr_archive.day_matches(u.id,u.person) z)
 select d.tid,d.day,m.ref,j.seat,t.side,m.detail->>'gagnant'=t.side,j.other,(j.other*2<=cardinality(j.people))=(j.seat*2<=cardinality(j.people)),j.people,m.detail
 from j join m on m.id=j.id and m.person=j.person and m.i=j.i join bcr_archive.days d on d.id=j.id
 cross join lateral (select case when j.seat*2<=cardinality(j.people) then 'A' else 'B' end side) t
$$;
drop function bcr_archive.matches_on(int[],int[],int[]);
drop function bcr_archive.season_of(date);
