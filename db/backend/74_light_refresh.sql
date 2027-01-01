-- 74 • Actualisation des statistiques : n'écrire que ce qui change, ne recalculer les cotes que depuis la première
-- semaine modifiée. Mêmes résultats, mêmes tables, mêmes fonctions publiques. Une transaction après 68 et 69.
-- Constat du 2026-12-31 : toutes les 15 minutes, un seul nouveau match faisait effacer puis réécrire toutes les places,
-- cotes, classements et divisions. C'était la partie la plus lente (86 s sur 190 sur le staging) et cela doublait la
-- taille des tables sur le disque.
--  1. sync_rows_v1 : aligne une table sur son nouveau contenu en ne touchant que les lignes différentes.
--  2. refresh_seats_v1 : compare match par match ; seuls les matchs nouveaux, corrigés ou retirés sont réécrits.
--  3. refresh_ratings_v2 : chaque semaine a une empreinte de ses places retenues. Le calcul repart de la première
--     semaine dont l'empreinte a changé. Une nouvelle calibration (une fois par semaine, 68) refait tout.
--  4. Classements, paires et divisions : calculés en entier comme avant, écrits avec sync_rows_v1.
--  5. Ancienne cote v1 : aucun écran ne la lit. Elle sort de l'actualisation et se refait une fois par nuit.
-- Après une migration qui change le calcul des cotes ou des places, tout refaire :
--   truncate bcr_stats.rating_weeks_v2; (cotes) ou delete from bcr_stats.seats_v1; (places), puis select bcr_stats.refresh_v1();
-- Retrait : db/rollback/74_light_refresh.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if to_regclass('bcr_stats.rating_calibration_v2') is null or to_regclass('bcr_stats.division_seasons') is null
  then raise exception '68 et 69 doivent être installées avant 74' using errcode='55000'; end if;
  if to_regclass('bcr_stats.rating_weeks_v2') is not null then raise exception '74 est déjà installée' using errcode='55000'; end if;
  if exists(select from (values
     ('refresh_seats_v1','da029a9503f522a0720ccfac0d4e5af7'),('refresh_core_v1','b70f3dca3bf1aeb780c653fe015074b0'),
     ('refresh_ratings_v2','4c4830fad7bf3a5448416042e5ba95d8'),('refresh_rankings_v1','45b40addaf5a0620b8980da29d503dc5'),
     ('refresh_ranking_players_v1','a31e22312fce093ee8662ca779a518e1'),('refresh_ranking_pairs_v1','5155a9e6c7ece8d3990b1bedd135946d'),
     ('refresh_divisions_v1','58dac2b82136c44e64d31ac5bc135a6d'),('rankings_at_v1','d58ecea3358f24f1e6f664e8748358c0')) v(f,h)
    left join pg_proc p on p.proname=v.f and p.pronamespace='bcr_stats'::regnamespace where md5(p.prosrc) is distinct from v.h)
  then raise exception 'Une fonction d''actualisation a changé. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

-- 1. p_rows : table temporaire faite avec « like p_table ». p_only : limite aux lignes d'une condition (mêmes colonnes).
create function bcr_stats.sync_rows_v1(p_table regclass, p_rows regclass, p_only text default 'true') returns bigint
language plpgsql set search_path=pg_catalog,bcr_stats as $$
declare k text; gone bigint; added bigint;
begin
 select string_agg(format('s.%1$I=t.%1$I',a.attname),' and ') into k from pg_index i
 join pg_attribute a on a.attrelid=i.indrelid and a.attnum=any(i.indkey) where i.indrelid=p_table and i.indisprimary;
 if k is null then raise exception 'Clé primaire absente : %',p_table using errcode='55000'; end if;
 execute format('delete from %s t where (%s) and not exists(select from %s s where %s and s::text=t::text)',p_table,p_only,p_rows,k);
 get diagnostics gone=row_count;
 execute format('insert into %s select s.* from %s s where (%s) and not exists(select from %s t where %s)',p_table,p_rows,p_only,p_table,k);
 get diagnostics added=row_count;
 return gone+added;
end $$;

-- 2. Une place dépend seulement de son match : roster, manches, gagnant, tableau et origine. Match identique, places identiques.
create or replace function bcr_stats.refresh_seats_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint; gone bigint; added bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists seat_matches(tournoi uuid,jour date,rencontre text,discipline text,origine text,
  joueurs jsonb,manches jsonb,vainqueur text) on commit drop;
 truncate seat_matches;
 insert into seat_matches select tournoi,jour,rencontre,discipline,origine,joueurs,manches,vainqueur from eligible_v1;
 analyze seat_matches;
 select count(distinct (tournoi,jour,rencontre)) into n from seat_matches;
 delete from seats_v1 s where not exists(select from seat_matches m
  where m.tournoi=s.tournoi and m.jour=s.jour and m.rencontre=s.rencontre and m.discipline=s.discipline
   and m.origine=s.origine and m.joueurs=s.roster and m.manches=s.games and (m.vainqueur='A')=(s.won=(s.side='A')));
 get diagnostics gone=row_count;
 with matches as materialized (
  select m.*,jsonb_array_length(joueurs)/2 k,
    array(select value from jsonb_array_elements_text(joueurs) with ordinality j(value,pos) order by pos) ids,
    s.* from seat_matches m
    cross join lateral (
     select sum(x)::int px,sum(y)::int py,count(*) filter(where x>y)::int gx,count(*) filter(where y>x)::int gy
     from (select (g->>0)::int x,(g->>1)::int y from jsonb_array_elements(manches) g) games
    ) s
  where not exists(select from seats_v1 e where e.tournoi=m.tournoi and e.jour=m.jour and e.rencontre=m.rencontre)
 )
 insert into seats_v1
 select ids[i],tournoi,jour,rencontre,discipline,origine,
   case when k=2 then ids[case when i%2=1 then i+1 else i-1 end] end,
   case when i<=k then ids[k+1:2*k] else ids[1:k] end,
   (i<=k)=(vainqueur='A'),
   case when i<=k then px else py end,case when i<=k then py else px end,
   case when i<=k then gx else gy end,case when i<=k then gy else gx end,
   joueurs,manches,case when i<=k then 'A' else 'B' end,(i-1)%k+1
 from matches cross join lateral generate_series(1,k*2) i;
 get diagnostics added=row_count;
 if (select count(*) from seats_v1)<>(select coalesce(sum(jsonb_array_length(joueurs)),0) from seat_matches)
 then raise exception 'incomplete seats'; end if;
 -- Les petits changements sont suivis par l'analyse automatique de PostgreSQL.
 if (gone+added)*10>(select count(*) from seats_v1) then analyze seats_v1; end if;
 insert into snapshot_v1(refreshed_at,matches) values(clock_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $$;

-- 5. L'ancienne cote v1 quitte refresh_core_v1. Même calcul, à part.
create or replace function bcr_stats.refresh_core_v1() returns bigint language sql
set search_path=pg_catalog,bcr_stats as $$ select refresh_seats_v1() $$;

create function bcr_stats.refresh_ratings_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date; expected bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists ratings_run_v1(like ratings_v1,primary key(player,pool,period_start)) on commit drop;
 truncate ratings_run_v1;
 for wk in select distinct date_trunc('week',jour::timestamp)::date from seats_v1 order by 1 loop
  with games as materialized (
   select *,case when partner is null then 'singles' else 'doubles' end pool
   from seats_v1 where date_trunc('week',jour::timestamp)::date=wk
  ), prior as materialized (
   select a.player,a.pool,coalesce(h.rating,1500) r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct player,pool from games) a
   left join lateral (
    select * from ratings_run_v1 h where (h.player,h.pool)=(a.player,a.pool) order by h.period_start desc limit 1
   ) h on true
  ), opponents as (
   select m.*,o.r+coalesce(op.r-part.r,0) opp_r,
      sqrt(o.dev^2+coalesce(op.dev^2+part.dev^2,0)) opp_dev
   from games m
   join prior o on (o.player,o.pool)=(m.opponents[1],m.pool)
   left join prior op on (op.player,op.pool)=(m.opponents[2],m.pool)
   left join prior part on (part.player,part.pool)=(m.partner,m.pool)
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  insert into ratings_run_v1
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
 select count(*) into expected from seats_v1;
 if (select coalesce(sum(played),0) from ratings_run_v1)<>expected then raise exception 'incomplete rating coverage'; end if;
 perform sync_rows_v1('ratings_v1','ratings_run_v1');
 return expected;
end $$;

-- 3. Empreinte des places retenues d'une semaine, au moment de son dernier calcul.
create table bcr_stats.rating_weeks_v2 (
 week date primary key, seats bigint not null check(seats>0), sig numeric not null
);
alter table bcr_stats.rating_weeks_v2 enable row level security;
revoke all on bcr_stats.rating_weeks_v2 from public,anon,authenticated,service_role;

-- Une passe : semaines de p_from (comprise) à p_before (non comprise). ratings_run contient déjà la dernière cote
-- d'avant p_from de chaque joueur. Calcul de 68, sans vider de table temporaire à chaque semaine.
drop function bcr_stats.rate_weeks_v2(date);
create function bcr_stats.rate_weeks_v2(p_from date, p_before date) returns void language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date;
begin
 truncate rating_prior;
 for wk in select distinct week from rated_v2 where week>=p_from and week<p_before order by 1 loop
  -- Départs calculés avec des fenêtres : des jointures entre listes non estimées prenaient l'essentiel du temps.
  insert into rating_prior
  with entered as materialized (select distinct player,pool,tournoi,discipline from rated_v2 where week=wk),
  prior as materialized (
   select a.player,a.pool,h.rating r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct player,pool from entered) a
   left join lateral (
    select * from ratings_run h where h.player=a.player and h.pool=a.pool order by h.period_start desc limit 1
   ) h on true
  ), entries as materialized (
   select e.*,coalesce(l.level,p.r) known from entered e join prior p using(player,pool) left join rating_levels_v2 l using(player,pool)
  ), draws as materialized (
   select *,coalesce(sum(known) over w,0) s,count(known) over w n from entries
   window w as (partition by pool,tournoi,discipline order by player collate "C" rows between unbounded preceding and unbounded following)
  ), starts as materialized (
   select player,pool,avg((s-coalesce(known,0)+1500)/(n-(known is not null)::int+1) order by tournoi,discipline collate "C") r from draws group by player,pool
  )
  select wk,p.player,p.pool,coalesce(p.r,s.r),p.vol,p.dev,p.n from prior p left join starts s using(player,pool);
  -- Double et mixte : moyenne d'équipe (16). Le rival équivalent vaut ma cote plus l'écart entre les deux moyennes.
  insert into ratings_run
  with opponents as (
   select m.*,
    case when m.partner is null then o.r else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from rated_v2 m
   join rating_prior me on me.week=wk and me.player=m.player and me.pool=m.pool
   join rating_prior o on o.week=wk and o.player=m.opponents[1] and o.pool=m.pool
   left join rating_prior op on op.week=wk and op.player=m.opponents[2] and op.pool=m.pool
   left join rating_prior part on part.week=wk and part.player=m.partner and part.pool=m.pool
   where m.week=wk
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join rating_prior a on a.week=wk and a.player=p.player and a.pool=p.pool
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
end $$;

create or replace function bcr_stats.refresh_ratings_v2() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare expected bigint; since date; monday date:=date_trunc('week',now() at time zone 'America/Toronto')::date;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,
  opponents text[],won boolean,discipline text,week date) on commit drop;
 create temporary table if not exists rating_prior(week date,player text,pool text,r float8,vol float8,dev float8,n int,
  primary key(week,player,pool)) on commit drop;
 create temporary table if not exists ratings_run(like ratings_v2,primary key(player,pool,period_start)) on commit drop;
 create temporary table if not exists rating_weeks_run(like rating_weeks_v2) on commit drop;
 truncate rated_v2,rating_weeks_run,ratings_run;
 insert into rated_v2 select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date
  from rated_seats_v2() r join seats_v1 s using(player,jour,tournoi,rencontre);
 get diagnostics expected=row_count;
 insert into rating_weeks_run select week,count(*),sum(hashtextextended(r::text,0)) from rated_v2 r group by week;
 -- Première semaine différente. Cotes effacées ou incomplètes : tout refaire.
 select min(week) into since from rating_weeks_run a full join rating_weeks_v2 b using(week)
  where a.seats is distinct from b.seats or a.sig is distinct from b.sig;
 if (select coalesce(sum(played),0) from ratings_v2)<>(select coalesce(sum(seats),0) from rating_weeks_v2)
  or not exists(select from rating_calibration_v2 where before_week=monday) then since:=date '1900-01-01'; end if;
 if since is null then return expected; end if;
 create index if not exists rated_v2_week on rated_v2(week);
 analyze rated_v2;
 if not exists(select from rating_calibration_v2 where before_week=monday) then
  delete from rating_levels_v2;
  for pass in 1..4 loop
   truncate ratings_run;
   perform rate_weeks_v2(since,monday);
   delete from rating_levels_v2;
   insert into rating_levels_v2
    select distinct on(player,pool) player,pool,rating from ratings_run order by player,pool,period_start desc;
   analyze rating_levels_v2;
  end loop;
  insert into rating_calibration_v2(before_week,seats)
   values(monday,(select count(*) from rated_v2 where week<monday))
   on conflict(singleton) do update set before_week=excluded.before_week,seats=excluded.seats,computed_at=clock_timestamp();
  truncate ratings_run;
 end if;
 insert into ratings_run select distinct on(player,pool) * from ratings_v2 where period_start<since order by player,pool,period_start desc;
 perform rate_weeks_v2(since,'infinity');
 perform sync_rows_v1('ratings_v2','ratings_run',format('period_start>=%L',since));
 perform sync_rows_v1('rating_weeks_v2','rating_weeks_run');
 if (select coalesce(sum(played),0) from ratings_v2)<>expected
 then raise exception 'incomplete rating coverage v2'; end if;
 return expected;
end $$;

-- 4. Mêmes calculs : seule l'écriture change.
do $$
declare x record; def text;
begin
 for x in select * from (values
  ('refresh_ranking_players_v1','ranking_players_v1',' delete from ranking_players_v1;'),
  ('refresh_ranking_pairs_v1','ranking_pairs_v1',' delete from ranking_pairs_v1;'),
  ('refresh_rankings_v1','rankings_v1',' delete from rankings_v1;'),
  ('refresh_divisions_v1','divisions_v1',' delete from divisions_v1;')) v(f,t,gone) loop
  def:=pg_get_functiondef(format('bcr_stats.%s()',x.f)::regprocedure);
  if length(def)-length(replace(def,x.gone,''))<>length(x.gone)
   or length(def)-length(replace(def,' insert into '||x.t,''))<>length(' insert into '||x.t)
   or (length(def)-length(replace(def,'get diagnostics n=row_count;','')))<>length('get diagnostics n=row_count;')
  then raise exception 'Repère introuvable ou répété dans %.',x.f using errcode='55000'; end if;
  def:=replace(def,x.gone,format(E' create temporary table if not exists next_%1$s(like %1$s) on commit drop;\n truncate next_%1$s;',x.t));
  def:=replace(def,' insert into '||x.t,' insert into next_'||x.t);
  def:=replace(def,'get diagnostics n=row_count;',format('get diagnostics n=row_count;%s perform sync_rows_v1(%L,%L);',chr(10),x.t,'next_'||x.t));
  execute def;
 end loop;
end $$;

-- 6. Avec toutes les provinces, 1 450 noms de tableaux et 8 000 joueurs : chaque place n'est lue qu'une fois pour les âges,
-- les âges d'un joueur sont regroupés et les paires se joignent en deux étapes (6,6 millions de lignes intermédiaires avant).
-- Les tris tiennent en mémoire au lieu d'écrire sur le disque. Mêmes lignes, mêmes rangs.
CREATE OR REPLACE FUNCTION bcr_stats.rankings_at_v1(p_day date)
 RETURNS TABLE(board text, scope text, area text, age text, rank integer, player text, partner text, rating double precision, rd double precision, matches integer, last_week date)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
 with cur as (
  select distinct on(player,pool) player,pool,rating,rd,total,period_start
  from ratings_v2 where period_start<=p_day order by player,pool,period_start desc
 ), listed as materialized (
  select ranking_board_v1(c.pool,p.gender) board,c.*,p.province,p.gender
  from cur c join ranking_players_v1 p using(player)
  where c.total>=15 and ranking_active_v1(c.period_start,p_day)
    and exists(select from bcr_app.directory d where d.id_bcr=c.player)
 ), played as materialized (
  select distinct player,discipline,jsonb_array_length(roster)/2 per_side from seats_v1
  where jour between (p_day-interval '12 months')::date and p_day
 ), ages as materialized (
  select distinct s.player,l.age from played s
  join (select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'age' age
        from (select distinct discipline,per_side from played offset 0) x offset 0) l
    on l.discipline=s.discipline and l.per_side=s.per_side
  where l.age ~ '^[UO][0-9]{1,2}$'
 ), age_sets as materialized (select player,array_agg(age) ages from ages group by player), overall as (
  select case gender when 'men' then 'OM' else 'OW' end board,player,province,
    avg(rating) rating,avg(rd) rd,sum(total)::int total,max(period_start) period_start
  from listed where gender is not null and board is not null group by player,gender,province
 ), solo as (
  select board,player,province,rating,rd,total,period_start from listed where board in ('MS','WS')
  union all select board,player,province,rating,rd,total,period_start from overall
 ), together as (
  select pool,player,partner,sum(matches)::int total,max(week) period_start
  from ranking_pairs_v1 where week<=p_day group by pool,player,partner
 ), sided as materialized (
  select t.pool,t.player,t.partner,t.total,t.period_start,a.gender,a.province,a.rating,a.rd
  from together t join listed a on a.player=t.player and a.pool=t.pool
  where ranking_active_v1(t.period_start,p_day)
 ), pairs as (
  select case when a.pool='mixed' then 'XD' when a.gender='men' and b.gender='men' then 'MD'
           when a.gender='women' and b.gender='women' then 'WD' end board,
    a.player,a.partner,a.province pa,b.province pb,(a.rating+b.rating)/2 rating,
    sqrt(a.rd^2+b.rd^2)/2 rd,a.total,a.period_start
  from sided a join listed b on b.player=a.partner and b.pool=a.pool
 ), expanded as (
  select l.board,g.scope,g.area,a.age,l.player,null::text partner,l.rating,l.rd,l.total,l.period_start
  from solo l
  cross join lateral (values ('canada',''),('province',l.province)) g(scope,area)
  left join age_sets x on x.player=l.player
  cross join lateral unnest(''::text||coalesce(x.ages,'{}')) a(age)
  where l.board is not null and g.area is not null
  union all
  select p.board,g.scope,g.area,a.age,p.player,p.partner,p.rating,p.rd,p.total,p.period_start
  from pairs p
  cross join lateral (select 'canada' scope,'' area union select 'province',x from unnest(array[p.pa,p.pb]) x
                      where x is not null) g
  left join age_sets x on x.player=p.player left join age_sets y on y.player=p.partner
  cross join lateral (select '' age union all (select unnest(x.ages) intersect select unnest(y.ages))) a
  where p.board is not null
 )
 select board,scope,area,age,
   (row_number() over(partition by board,scope,area,age
     order by rating desc,rd,total desc,player collate "C",partner collate "C"))::int,
   player,partner,rating,rd,total,period_start
 from expanded
$function$;
alter function bcr_stats.rated_seats_v2() set enable_mergejoin=off;
alter function bcr_stats.rated_seats_v2() set work_mem='16MB';
alter function bcr_stats.refresh_v1() set work_mem='16MB';

revoke all on function bcr_stats.sync_rows_v1(regclass,regclass,text),bcr_stats.refresh_ratings_v1(),bcr_stats.rate_weeks_v2(date,date),
 bcr_stats.refresh_seats_v1(),bcr_stats.refresh_core_v1(),bcr_stats.refresh_ratings_v2() from public,anon,authenticated,service_role;

-- Tâche de nuit (3 h 50 à Montréal en hiver) : « bcr-staging-… » sur staging, « bcr-… » en production.
do $$ begin
 if to_regclass('cron.job') is null then return; end if;
 perform cron.schedule(case when exists(select from cron.job where jobname='bcr-staging-monitor') then 'bcr-staging-' else 'bcr-' end||'cotes-v1',
  '50 8 * * *','select bcr_stats.refresh_ratings_v1();');
end $$;

-- La calibration du lundi refait cinq passes. La limite habituelle de 2 minutes par requête laisserait les statistiques
-- figées toute la semaine : cette tâche a droit à 10 minutes. Les autres tâches gardent leur limite.
do $$ begin
 if to_regclass('cron.job') is null then return; end if;
 perform cron.schedule(jobname,schedule,'set statement_timeout=''10min''; select bcr_stats.refresh_if_new_v1();')
  from cron.job where command ~ '^\s*select bcr_stats\.refresh_if_new_v1\(\);?\s*$';
end $$;
