-- Retrait de 69 : seuils fixes de 22 (divisions-v1), carte de 49. Tout se recalcule depuis les cotes.
do $$ begin
  if to_regclass('bcr_stats.division_seasons') is null then raise exception '69 n''est pas installée' using errcode='55000'; end if;
end $$;
delete from bcr_stats.milestones_v1 where version='divisions-v2';
delete from bcr_stats.divisions_v1 where version='divisions-v2';
create or replace function bcr_stats.refresh_divisions_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare v division_versions; mins int[]; rec record; cur text:=''; prev int; t int; n bigint;
  a_player text[]:='{}'; a_pool text[]:='{}'; a_week date[]:='{}'; a_rating int[]:='{}'; a_tier int[]:='{}';
  st rankings_state_v1; wk date;
begin
 perform pg_advisory_xact_lock(63982572);
 select * into v from division_versions where active;
 if not found then raise exception 'Aucune version de divisions active' using errcode='55000'; end if;
 select array_agg(min_rating order by tier) filter (where tier>1) into mins from division_tiers where version=v.version;
 if not exists(select from division_tiers where version=v.version and tier=1)
   or (select count(*) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or (select max(tier) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or exists(select from unnest(mins) with ordinality a(m,i) where i>1 and m-mins[i-1]<=v.demotion_buffer)
   or (array_length(mins,1)>0 and mins[1]-v.demotion_buffer<0)
 then raise exception 'Paliers de % incohérents', v.version using errcode='55000'; end if;

 for rec in select player,pool,period_start,round(rating)::int r from ratings_v2
   where total>=v.min_matches order by player,pool,period_start loop
   if rec.player||'|'||rec.pool<>cur then cur:=rec.player||'|'||rec.pool; prev:=null; end if;
   t:=division_step_v1(mins,v.demotion_buffer,rec.r,prev);
   a_player:=a_player||rec.player; a_pool:=a_pool||rec.pool; a_week:=a_week||rec.period_start;
   a_rating:=a_rating||rec.r; a_tier:=a_tier||t; prev:=t;
 end loop;
 delete from divisions_v1;
 insert into divisions_v1(version,player,pool,period_start,rating,tier)
   select v.version,x.p,x.o,x.w,x.r,x.t from unnest(a_player,a_pool,a_week,a_rating,a_tier) x(p,o,w,r,t);
 get diagnostics n=row_count;

 -- Jalons tirés de la cote : recalculés en entier (une correction tardive peut en retirer ou en déplacer).
 -- Les jalons d'une version de divisions inactive sont conservés tels quels.
 create temp table pg_temp.derived_milestones on commit drop as
 select player,pool,kind,version,week,tier,rating from (
   select distinct on (player,pool) player,pool,'division_first'::text kind,version,period_start week,tier::smallint tier,rating
   from divisions_v1 order by player,pool,period_start
 ) f
 union all
 select player,pool,'division_up',version,period_start,tier,rating from (
   select d.*,lag(tier) over(partition by player,pool order by period_start) pt from divisions_v1 d
 ) u where pt is not null and tier>pt
 union all
 select player,pool,'personal_best','bcr-glicko2-v2',period_start,null,r from (
   select player,pool,period_start,round(rating)::int r,
     max(round(rating)::int) over(partition by player,pool order by period_start
       rows between unbounded preceding and 1 preceding) pm
   from ratings_v2 where total>=v.min_matches
 ) b where pm is not null and r>pm;
 delete from milestones_v1 m
   where ((m.kind in ('division_first','division_up') and m.version=v.version)
       or (m.kind='personal_best' and m.version='bcr-glicko2-v2'))
     and not exists(select from pg_temp.derived_milestones d
       where (d.player,d.pool,d.kind,d.version,d.week)=(m.player,m.pool,m.kind,m.version,m.week));
 insert into milestones_v1(player,pool,kind,version,week,tier,rating)
   select player,pool,kind,version,week,tier,rating from pg_temp.derived_milestones
 on conflict(player,pool,kind,version,week) do update set tier=excluded.tier,rating=excluded.rating
   where (milestones_v1.tier,milestones_v1.rating) is distinct from (excluded.tier,excluded.rating);
 drop table pg_temp.derived_milestones;

 -- Jalons de rang : notés à partir de l'installation (l'historique des rangs n'est pas conservé), jamais retirés.
 -- Entrée dans un seuil de la liste canadienne toutes catégories de la discipline, ou première fois.
 select * into st from rankings_state_v1 where singleton;
 if found then
   wk:=date_trunc('week',st.as_of::timestamp)::date;
   insert into milestones_v1(player,pool,kind,version,week,rank,board)
   select r.player,board_pool_v1(r.board),k.kind,'rankings-v1',wk,r.rank,r.board
   from rankings_v1 r join (values ('top_100',100),('top_50',50),('top_10',10),('number_1',1)) k(kind,lim) on r.rank<=k.lim
   where r.scope='canada' and r.age='' and r.board in ('MS','WS','MD','WD','XD')
     and (r.previous_rank is null or r.previous_rank>k.lim
       or not exists(select from milestones_v1 m where m.player=r.player and m.pool=board_pool_v1(r.board)
         and m.kind=k.kind and m.version='rankings-v1'))
   on conflict(player,pool,kind,version,week) do nothing;
 end if;
 return n;
end $$;
create or replace function bcr_app.division_card(p_player text, p_pool text)
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
 select jsonb_build_object('version',v.version,'tier',d.tier,'name',bcr_app.division_name(v.version,d.tier),
   'min_rating',t.min_rating,'rating',d.rating,
   'demotion_below',case when d.tier>1 then t.min_rating-v.demotion_buffer end,
   'since',(select min(s.period_start) from bcr_stats.divisions_v1 s
     where s.version=v.version and s.player=p_player and s.pool=p_pool
       and s.period_start>coalesce((select max(o.period_start) from bcr_stats.divisions_v1 o
         where o.version=v.version and o.player=p_player and o.pool=p_pool and o.tier<>d.tier),'-infinity'::date)),
   'next',(select jsonb_build_object('tier',x.tier,'name',jsonb_build_object('fr',x.name_fr,'en',x.name_en),
       'min_rating',x.min_rating,'points_to_go',x.min_rating-d.rating)
     from bcr_stats.division_tiers x where x.version=v.version and x.tier=d.tier+1))
 from bcr_stats.division_versions v
 join lateral (select s.tier,s.rating from bcr_stats.divisions_v1 s
   where s.version=v.version and s.player=p_player and s.pool=p_pool order by s.period_start desc limit 1) d on true
 join bcr_stats.division_tiers t on t.version=v.version and t.tier=d.tier
 where v.active
  loop return _bcr_r; end loop;
  return null;
end
$function$;
drop function bcr_stats.fix_division_seasons_v1(text);
drop function bcr_stats.division_mins_v1(text,date);
drop function bcr_stats.division_season_v1(date);
drop table bcr_stats.division_seasons;
drop table bcr_stats.division_shares;
delete from bcr_stats.division_tiers where version='divisions-v2';
delete from bcr_stats.division_versions where version='divisions-v2';
update bcr_stats.division_versions set active=true where version='divisions-v1';
revoke all on function bcr_stats.refresh_divisions_v1(),bcr_app.division_card(text,text) from public,anon,authenticated,service_role;
do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_divisions_v1(); end if;
end $$;
