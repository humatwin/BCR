-- Retrait de 74 : fonctions d'actualisation de 04, 17, 22, 42, 68 et 69 remises telles quelles. Aucune cote effacée.
-- Une transaction. Ensuite, dans une transaction distincte : select bcr_stats.refresh_v1();
do $$ begin
  if to_regclass('bcr_stats.rating_weeks_v2') is null then raise exception '74 n''est pas installée' using errcode='55000'; end if;
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobname) from cron.job where jobname in ('bcr-staging-cotes-v1','bcr-cotes-v1');
    perform cron.schedule(jobname,schedule,'select bcr_stats.refresh_if_new_v1();') from cron.job where command like 'set statement_timeout=%refresh_if_new_v1();';
  end if;
end $$;
drop function bcr_stats.rate_weeks_v2(date,date);
drop function bcr_stats.refresh_ratings_v1();
drop table bcr_stats.rating_weeks_v2;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_seats_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 delete from seats_v1;
 with matches as materialized (
  select m.*,jsonb_array_length(joueurs)/2 k,
    array(select value from jsonb_array_elements_text(joueurs) with ordinality j(value,pos) order by pos) ids,
    s.* from eligible_v1 m
    cross join lateral (
     select sum(x)::int px,sum(y)::int py,count(*) filter(where x>y)::int gx,count(*) filter(where y>x)::int gy
     from (select (g->>0)::int x,(g->>1)::int y from jsonb_array_elements(manches) g) games
    ) s
 ), saved as (
 insert into seats_v1
 select ids[i],tournoi,jour,rencontre,discipline,origine,
   case when k=2 then ids[case when i%2=1 then i+1 else i-1 end] end,
   case when i<=k then ids[k+1:2*k] else ids[1:k] end,
   (i<=k)=(vainqueur='A'),
   case when i<=k then px else py end,case when i<=k then py else px end,
   case when i<=k then gx else gy end,case when i<=k then gy else gx end,
   joueurs,manches,case when i<=k then 'A' else 'B' end,(i-1)%k+1
 from matches cross join lateral generate_series(1,k*2) i
 returning tournoi,jour,rencontre
 )
 select count(distinct (tournoi,jour,rencontre)) into n from saved;
 insert into snapshot_v1(refreshed_at,matches) values(clock_timestamp(),n)
 on conflict(singleton) do update set refreshed_at=excluded.refreshed_at,matches=excluded.matches;
 return n;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_core_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare wk date; matches bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 matches:=refresh_seats_v1();
 analyze seats_v1;
 delete from ratings_v1;
 for wk in select distinct date_trunc('week',jour::timestamp)::date from seats_v1 order by 1 loop
  with games as materialized (
   select *,case when partner is null then 'singles' else 'doubles' end pool
   from seats_v1 where date_trunc('week',jour::timestamp)::date=wk
  ), prior as materialized (
   select a.player,a.pool,coalesce(h.rating,1500) r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct player,pool from games) a
   left join lateral (
    select * from ratings_v1 h where (h.player,h.pool)=(a.player,a.pool)
     and h.period_start<wk order by h.period_start desc limit 1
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
  insert into ratings_v1
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
 if (select coalesce(sum(played),0) from ratings_v1)<>(select count(*) from seats_v1)
 then raise exception 'incomplete rating coverage'; end if;
 return matches;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.rate_weeks_v2(p_before date)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare wk date;
begin
 truncate ratings_run;
 for wk in select distinct week from rated_v2 where week<p_before order by 1 loop
  truncate rating_prior;
  insert into rating_prior
  select a.player,a.pool,h.rating,coalesce(h.sigma,0.06),
   coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350),coalesce(h.total,0)
  from (select distinct player,pool from rated_v2 where week=wk) a
  left join lateral (
   select * from ratings_run h where (h.player,h.pool)=(a.player,a.pool) order by h.period_start desc limit 1
  ) h on true;
  analyze rating_prior;
  with entries as materialized (
   select e.*,coalesce(l.level,p.r) known
   from (select distinct player,pool,tournoi,discipline from rated_v2 where week=wk) e
   join rating_prior p using(player,pool) left join rating_levels_v2 l using(player,pool)
  ), draws as materialized (
   select pool,tournoi,discipline,coalesce(sum(known order by player collate "C"),0) s,count(known) n from entries group by pool,tournoi,discipline
  ), starts as materialized (
   select e.player,e.pool,avg((d.s-coalesce(e.known,0)+1500)/(d.n-(e.known is not null)::int+1) order by e.tournoi,e.discipline collate "C") r
   from entries e join draws d using(pool,tournoi,discipline) group by e.player,e.pool
  )
  update rating_prior p set r=s.r from starts s where p.r is null and (s.player,s.pool)=(p.player,p.pool);
  -- Double et mixte : moyenne d'équipe (16). Le rival équivalent vaut ma cote plus l'écart entre les deux moyennes.
  insert into ratings_run
  with opponents as (
   select m.*,
    case when m.partner is null then o.r else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from rated_v2 m
   join rating_prior me on (me.player,me.pool)=(m.player,m.pool)
   join rating_prior o on (o.player,o.pool)=(m.opponents[1],m.pool)
   left join rating_prior op on (op.player,op.pool)=(m.opponents[2],m.pool)
   left join rating_prior part on (part.player,part.pool)=(m.partner,m.pool)
   where m.week=wk
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join rating_prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_ratings_v2()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare expected bigint; monday date:=date_trunc('week',now() at time zone 'America/Toronto')::date;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists rated_v2(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,
  opponents text[],won boolean,discipline text,week date) on commit drop;
 create temporary table if not exists rating_prior(player text,pool text,r float8,vol float8,dev float8,n int,primary key(player,pool)) on commit drop;
 create temporary table if not exists ratings_run(player text,pool text,period_start date,rating float8,rd float8,sigma float8,
  played int,total int,primary key(player,pool,period_start)) on commit drop;
 truncate rated_v2;
 insert into rated_v2 select r.*,s.discipline,date_trunc('week',r.jour::timestamp)::date
  from rated_seats_v2() r join seats_v1 s using(player,jour,tournoi,rencontre);
 get diagnostics expected=row_count;
 create index if not exists rated_v2_week on rated_v2(week);
 analyze rated_v2;
 if not exists(select from rating_calibration_v2 where before_week=monday) then
  delete from rating_levels_v2;
  for pass in 1..4 loop
   perform rate_weeks_v2(monday);
   delete from rating_levels_v2;
   insert into rating_levels_v2
    select distinct on(player,pool) player,pool,rating from ratings_run order by player,pool,period_start desc;
   analyze rating_levels_v2;
  end loop;
  insert into rating_calibration_v2(before_week,seats)
   values(monday,(select count(*) from rated_v2 where week<monday))
   on conflict(singleton) do update set before_week=excluded.before_week,seats=excluded.seats,computed_at=clock_timestamp();
 end if;
 perform rate_weeks_v2('infinity');
 delete from ratings_v2;
 insert into ratings_v2 select * from ratings_run;
 if (select coalesce(sum(played),0) from ratings_v2)<>expected
 then raise exception 'incomplete rating coverage v2'; end if;
 return expected;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_ranking_players_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare n bigint;
begin
 delete from ranking_players_v1;
 with rated as materialized (select distinct player from ratings_v2),
 labels as materialized (
  select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'gender' g
  from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1) l
 ), draws as (
  select s.player,count(*) filter(where l.g='men')::int men,count(*) filter(where l.g='women')::int women
  from seats_v1 s join labels l on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.player in (select player from rated) group by s.player
 ), abc as (
  select r.id_bcr player,case when bool_or(a.class_label ~* '\mmas$') and bool_or(a.class_label ~* '\mfem$') then 'both'
    when bool_or(a.class_label ~* '\mmas$') then 'men' when bool_or(a.class_label ~* '\mfem$') then 'women' end g
  from bcr_sync.current_abc a join bcr_actif.registre r on r.cle_interne='member|'||a.member_no
  where r.id_bcr in (select player from rated) group by r.id_bcr
 ), declared as (
  select d.id_bcr player,d.fields
  from bcr_app.profile_details d
  join bcr_app.account_settings a on a.user_id=d.author_id and a.age_band='adult' and a.blocked_at is null
  where d.id_bcr in (select player from rated) and bcr_app.profile_owner(d.id_bcr)=d.author_id
 ), merged as (
  select p.player,coalesce(dr.men,0) men,coalesce(dr.women,0) women,abc.g abc_g,o.gender admin_g,
    (coalesce(dr.men,0)>0 or coalesce(abc.g in ('men','both'),false)) has_m,
    (coalesce(dr.women,0)>0 or coalesce(abc.g in ('women','both'),false)) has_w,
    case when de.fields->>'province' in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
      then de.fields->>'province' end decl_prov
  from rated p left join draws dr using(player) left join abc using(player) left join declared de using(player)
  left join bcr_app.ranking_genders o on o.id_bcr=p.player
 ), placed as (
  select m.*,coalesce(decl_prov,case when abc_g is not null then 'QC' end) prov,
    case when decl_prov is not null then 'declared' when abc_g is not null then 'abc' end prov_src
  from merged m
 )
 insert into ranking_players_v1
 select player,
   case when admin_g in ('men','women') then admin_g when admin_g is null and has_m<>has_w then
     case when has_m then 'men' else 'women' end end,
   case when admin_g='none' then 'excluded' when admin_g is not null then 'admin'
     when has_m and has_w then 'conflict' when has_m or has_w then 'rule' else 'unknown' end,
   men,women,abc_g,prov,prov_src
 from placed;
 get diagnostics n=row_count;
 return n;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_ranking_pairs_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare n bigint;
begin
 delete from ranking_pairs_v1;
 insert into ranking_pairs_v1(pool,player,partner,week,matches)
 select pool,a,b,wk,count(distinct (tournoi,jour,rencontre))::int
 from (select pool,tournoi,jour,rencontre,date_trunc('week',jour::timestamp)::date wk,
         case when player<partner collate "C" then player else partner end a,
         case when player<partner collate "C" then partner else player end b
       from rated_seats_v2() where pool in ('doubles','mixed') and partner is not null and partner<>player) s
 group by pool,a,b,wk;
 get diagnostics n=row_count;
 return n;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_rankings_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare today date:=(statement_timestamp() at time zone 'America/Montreal')::date; before date; n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 before:=date_trunc('week',today::timestamp)::date-1;
 perform refresh_ranking_players_v1();
 perform refresh_ranking_pairs_v1();
 delete from rankings_v1;
 insert into rankings_v1(board,scope,area,age,rank,player,partner,previous_rank,rating,rd,matches,last_week)
 select c.board,c.scope,c.area,c.age,c.rank,c.player,c.partner,p.rank,c.rating,c.rd,c.matches,c.last_week
 from rankings_at_v1(today) c
 left join rankings_at_v1(before) p on (p.board,p.scope,p.area,p.age,p.player)=(c.board,c.scope,c.area,c.age,c.player)
   and p.partner is not distinct from c.partner;
 get diagnostics n=row_count;
 insert into rankings_state_v1(as_of,compared_to) values(today,before)
 on conflict(singleton) do update set as_of=excluded.as_of,compared_to=excluded.compared_to;
 return n;
end $function$;

CREATE OR REPLACE FUNCTION bcr_stats.refresh_divisions_v1()
 RETURNS bigint
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'bcr_stats'
AS $function$
declare v division_versions; mins int[]; rec record; cur text:=''; prev int; t int; n bigint;
  a_player text[]:='{}'; a_pool text[]:='{}'; a_week date[]:='{}'; a_rating int[]:='{}'; a_tier int[]:='{}';
  st rankings_state_v1; wk date;
begin
 perform pg_advisory_xact_lock(63982572);
 select * into v from division_versions where active;
 if not found then raise exception 'Aucune version de divisions active' using errcode='55000'; end if;
 perform fix_division_seasons_v1(v.version);
 select array_agg(min_rating order by tier) filter (where tier>1) into mins from division_tiers where version=v.version;
 if not exists(select from division_tiers where version=v.version and tier=1)
   or (select count(*) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or (select max(tier) from division_tiers where version=v.version)<>coalesce(array_length(mins,1),0)+1
   or exists(select from unnest(mins) with ordinality a(m,i) where i>1 and m-mins[i-1]<=v.demotion_buffer)
   or (array_length(mins,1)>0 and mins[1]-v.demotion_buffer<0)
 then raise exception 'Paliers de % incohérents', v.version using errcode='55000'; end if;

 for rec in with w as materialized (
     select period_start,division_mins_v1(v.version,period_start) mins from (select distinct period_start from ratings_v2) d)
   select r.player,r.pool,r.period_start,round(r.rating)::int r,w.mins from ratings_v2 r join w using(period_start)
   where r.total>=v.min_matches order by r.player,r.pool,r.period_start loop
   if rec.player||'|'||rec.pool<>cur then cur:=rec.player||'|'||rec.pool; prev:=null; end if;
   t:=division_step_v1(rec.mins,v.demotion_buffer,rec.r,prev);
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
end $function$;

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
 ), ages as materialized (
  select distinct s.player,l.age from seats_v1 s
  join (select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'age' age
        from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1
              where jour between (p_day-interval '12 months')::date and p_day offset 0) x offset 0) l
    on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.jour between (p_day-interval '12 months')::date and p_day and l.age ~ '^[UO][0-9]{1,2}$'
 ), overall as (
  select case gender when 'men' then 'OM' else 'OW' end board,player,province,
    avg(rating) rating,avg(rd) rd,sum(total)::int total,max(period_start) period_start
  from listed where gender is not null and board is not null group by player,gender,province
 ), solo as (
  select board,player,province,rating,rd,total,period_start from listed where board in ('MS','WS')
  union all select board,player,province,rating,rd,total,period_start from overall
 ), together as (
  select pool,player,partner,sum(matches)::int total,max(week) period_start
  from ranking_pairs_v1 where week<=p_day group by pool,player,partner
 ), pairs as (
  select case when t.pool='mixed' then 'XD' when a.gender='men' and b.gender='men' then 'MD'
           when a.gender='women' and b.gender='women' then 'WD' end board,
    t.player,t.partner,a.province pa,b.province pb,(a.rating+b.rating)/2 rating,
    sqrt(a.rd^2+b.rd^2)/2 rd,t.total,t.period_start
  from together t
  join listed a on a.player=t.player and a.pool=t.pool
  join listed b on b.player=t.partner and b.pool=t.pool
  where ranking_active_v1(t.period_start,p_day)
 ), expanded as (
  select l.board,g.scope,g.area,a.age,l.player,null::text partner,l.rating,l.rd,l.total,l.period_start
  from solo l
  cross join lateral (values ('canada',''),('province',l.province)) g(scope,area)
  cross join lateral (select '' age union all select x.age from ages x where x.player=l.player) a
  where l.board is not null and g.area is not null
  union all
  select p.board,g.scope,g.area,a.age,p.player,p.partner,p.rating,p.rd,p.total,p.period_start
  from pairs p
  cross join lateral (select 'canada' scope,'' area union select 'province',x from unnest(array[p.pa,p.pb]) x
                      where x is not null) g
  cross join lateral (select '' age union all select x.age from ages x join ages y on y.age=x.age and y.player=p.partner
                      where x.player=p.player) a
  where p.board is not null
 )
 select board,scope,area,age,
   (row_number() over(partition by board,scope,area,age
     order by rating desc,rd,total desc,player collate "C",partner collate "C"))::int,
   player,partner,rating,rd,total,period_start
 from expanded
$function$;
alter function bcr_stats.rated_seats_v2() reset enable_mergejoin;
alter function bcr_stats.rated_seats_v2() reset work_mem;
alter function bcr_stats.refresh_v1() reset work_mem;

drop function bcr_stats.sync_rows_v1(regclass,regclass,text);
revoke all on function bcr_stats.rate_weeks_v2(date) from public,anon,authenticated,service_role;
