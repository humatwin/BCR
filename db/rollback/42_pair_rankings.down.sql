-- Retrait de 42, sans CASCADE : retour aux classements individuels de 17 en double et en mixte.
-- Restaure rankings_at_v1 et refresh_rankings_v1 (17), bcr_rankings_v1 et bcr_ranking_filters_v1 (17),
-- ranking_item, bcr_ranking_position_v1 et refresh_v1 (22), puis recalcule les classements.
-- Les jalons de rang déjà attribués aux partenaires sont conservés (ils ne se recalculent pas, comme en 22).
lock table bcr_stats.rankings_v1 in access exclusive mode;
do $$ begin
  if to_regclass('bcr_stats.ranking_pairs_v1') is null
  then raise exception '42 n''est pas installée' using errcode='55000'; end if;
end $$;

create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 perform refresh_divisions_v1();
 return n;
end $$;
drop function bcr_stats.refresh_partner_milestones_v1();

drop function bcr_stats.rankings_at_v1(date);
create function bcr_stats.rankings_at_v1(p_day date)
returns table(board text,scope text,area text,age text,rank int,player text,
  rating double precision,rd double precision,matches int,last_week date)
language sql stable set search_path=pg_catalog,bcr_stats as $$
 with cur as (
  select distinct on(player,pool) player,pool,rating,rd,total,period_start
  from ratings_v2 where period_start<=p_day order by player,pool,period_start desc
 ), listed as (
  select ranking_board_v1(c.pool,p.gender) board,c.*,p.province,p.gender
  from cur c join ranking_players_v1 p using(player)
  where c.total>=15 and ranking_active_v1(c.period_start,p_day)
    and exists(select from bcr_app.directory d where d.id_bcr=c.player)
 ), ages as materialized (
  select distinct s.player,l.age from seats_v1 s
  join (select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'age' age
        from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1
              where jour between (p_day-interval '12 months')::date and p_day) x) l
    on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2
  where s.jour between (p_day-interval '12 months')::date and p_day and l.age ~ '^[UO][0-9]{1,2}$'
 ), overall as (
  select case gender when 'men' then 'OM' else 'OW' end board,player,province,
    avg(rating) rating,avg(rd) rd,sum(total)::int total,max(period_start) period_start
  from listed where gender is not null and board is not null group by player,gender,province
 ), boards as (
  select board,player,province,rating,rd,total,period_start from listed
  union all select board,player,province,rating,rd,total,period_start from overall
 ), expanded as (
  select l.board,g.scope,g.area,a.age,l.player,l.rating,l.rd,l.total,l.period_start
  from boards l
  cross join lateral (values ('canada',''),('province',l.province)) g(scope,area)
  cross join lateral (select '' age union all select x.age from ages x where x.player=l.player) a
  where l.board is not null and g.area is not null
 )
 select board,scope,area,age,
   (row_number() over(partition by board,scope,area,age
     order by rating desc,rd,total desc,player collate "C"))::int,
   player,rating,rd,total,period_start
 from expanded
$$;

create or replace function bcr_stats.refresh_rankings_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare today date:=(statement_timestamp() at time zone 'America/Montreal')::date; before date; n bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 before:=date_trunc('week',today::timestamp)::date-1;
 perform refresh_ranking_players_v1();
 delete from rankings_v1;
 insert into rankings_v1
 select c.board,c.scope,c.area,c.age,c.rank,c.player,p.rank,c.rating,c.rd,c.matches,c.last_week
 from rankings_at_v1(today) c
 left join rankings_at_v1(before) p using(board,scope,area,age,player);
 get diagnostics n=row_count;
 insert into rankings_state_v1(as_of,compared_to) values(today,before)
 on conflict(singleton) do update set as_of=excluded.as_of,compared_to=excluded.compared_to;
 return n;
end $$;

drop function bcr_stats.refresh_ranking_pairs_v1();
revoke all on all functions in schema bcr_stats from public,anon,authenticated;

create or replace function bcr_app.ranking_item(r bcr_stats.rankings_v1)
returns jsonb language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object('rank',r.rank,'previous_rank',r.previous_rank,
    'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
      when r.previous_rank<r.rank then 'down' else 'same' end,
    'id_bcr',r.player,'name',(select nom from bcr_actif.registre where id_bcr=r.player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=r.player),
    'rating',round(r.rating::numeric,1),'uncertainty',round(r.rd::numeric,1),
    'matches',r.matches,'last_week',r.last_week,
    'division',case when r.board in ('OM','OW') then null else bcr_app.division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
$$;

drop function bcr_app.ranking_member(text,text);

create or replace function public.bcr_rankings_v1(p_board text,p_scope text default 'canada',p_area text default null,
  p_age text default null,p_limit int default 50,p_offset int default 0,p_snapshot timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; st bcr_stats.rankings_state_v1; a text:=coalesce(p_area,''); g text:=coalesce(p_age,'');
  total int; items jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD','OM','OW')
    or p_scope is null or p_scope not in ('canada','province')
    or (p_scope='canada' and p_area is not null)
    or (p_scope='province' and (p_area is null or p_area not in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')))
    or (p_age is not null and p_age !~ '^[UO][0-9]{1,2}$')
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000
    or (p_offset>0 and p_snapshot is null) then return bcr_app.ranking_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  if p_snapshot is not null and p_snapshot is distinct from stamp then return bcr_app.ranking_error('conflict'); end if;
  select * into st from bcr_stats.rankings_state_v1 where singleton;
  select count(*) into total from bcr_stats.rankings_v1 r
    where r.board=p_board and r.scope=p_scope and r.area=a and r.age=g;
  select coalesce(jsonb_agg(x.item order by x.rank),'[]') into items from (
    select bcr_app.ranking_item(r) item,r.rank from bcr_stats.rankings_v1 r
    where r.board=p_board and r.scope=p_scope and r.area=a and r.age=g
      and r.rank>p_offset order by r.rank limit p_limit) x;
  return jsonb_build_object('ok',true,'snapshot',stamp,'as_of',st.as_of,'compared_to',st.compared_to,
    'version','bcr-glicko2-v2','board',p_board,'scope',p_scope,'area',p_area,'age',p_age,
    'rules',jsonb_build_object('min_matches',15,'inactive_after_months',12),
    'total',total,'items',items,
    'next_offset',case when p_offset+p_limit<total then p_offset+p_limit end);
end $$;

create or replace function public.bcr_ranking_filters_v1(p_board text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; provinces jsonb; ages jsonb;
begin
  if p_board is null or p_board not in ('MS','WS','MD','WD','XD','OM','OW') then return bcr_app.ranking_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select coalesce(jsonb_agg(jsonb_build_object('province',area,'players',n) order by area),'[]') into provinces
    from (select area,count(*) n from bcr_stats.rankings_v1 where board=p_board and scope='province' and age='' group by area) x;
  select coalesce(jsonb_agg(jsonb_build_object('age',age,'players',n) order by age),'[]') into ages
    from (select age,count(*) n from bcr_stats.rankings_v1 where board=p_board and scope='canada' and age<>'' group by age) x;
  return jsonb_build_object('ok',true,'snapshot',stamp,'board',p_board,
    'provinces',provinces,'ages',ages);
end $$;

create or replace function public.bcr_ranking_position_v1(p_player text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; st bcr_stats.rankings_state_v1; positions jsonb; pools jsonb; pl bcr_stats.ranking_players_v1;
begin
  if p_player is null or length(p_player)>60 then return bcr_app.ranking_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.ranking_error('player_unavailable'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select * into st from bcr_stats.rankings_state_v1 where singleton;
  select * into pl from bcr_stats.ranking_players_v1 where player=p_player;
  select coalesce(jsonb_agg(jsonb_build_object('board',r.board,'scope',r.scope,'area',nullif(r.area,''),
      'age',nullif(r.age,''),'rank',r.rank,'previous_rank',r.previous_rank,
      'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
        when r.previous_rank<r.rank then 'down' else 'same' end,
      'of',(select count(*) from bcr_stats.rankings_v1 x where (x.board,x.scope,x.area,x.age)=(r.board,r.scope,r.area,r.age)))
      order by r.board,case r.scope when 'canada' then 1 else 2 end,r.age),'[]') into positions
    from bcr_stats.rankings_v1 r where r.player=p_player;
  select jsonb_agg(jsonb_build_object('pool',p.pool,'board',bcr_stats.ranking_board_v1(p.pool,pl.gender),
      'matches',c.total,'last_week',c.period_start,
      'state',case when c.total is null then 'no_rating'
        when exists(select from bcr_stats.rankings_v1 r where r.player=p_player and r.scope='canada' and r.age=''
          and r.board=bcr_stats.ranking_board_v1(p.pool,pl.gender)) then 'ranked'
        when c.total<15 then 'provisional'
        when not bcr_stats.ranking_active_v1(c.period_start,st.as_of) then 'inactive'
        when bcr_stats.ranking_board_v1(p.pool,pl.gender) is null then 'gender_unknown'
        else 'pending_refresh' end,
      'division',bcr_app.division_card(p_player,p.pool),
      'matches_to_division',case when c.total is not null then bcr_app.division_missing(c.total) end) order by p.n) into pools
    from (values ('singles',1),('doubles',2),('mixed',3)) p(pool,n)
    left join lateral (select total,period_start from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p.pool
      order by period_start desc limit 1) c on true;
  return jsonb_build_object('ok',true,'snapshot',stamp,'as_of',st.as_of,'compared_to',st.compared_to,
    'id_bcr',p_player,'province',pl.province,'positions',positions,'pools',pools,
    'national',bcr_app.national_positions(p_player));
end $$;

revoke all on function bcr_app.ranking_item(bcr_stats.rankings_v1),
  public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  public.bcr_ranking_filters_v1(text),public.bcr_ranking_position_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  public.bcr_ranking_filters_v1(text),public.bcr_ranking_position_v1(text) to anon,authenticated;

delete from bcr_stats.rankings_v1;
drop index bcr_stats.rankings_partner;
alter table bcr_stats.rankings_v1
  drop constraint rankings_v1_matches_check,
  drop constraint rankings_v1_pair_order_check,
  drop constraint rankings_v1_pair_check,
  drop constraint rankings_v1_entry_key,
  drop column partner,
  add constraint rankings_v1_matches_check check(matches>=15),
  add constraint rankings_v1_board_scope_area_age_player_key unique(board,scope,area,age,player);
drop table bcr_stats.ranking_pairs_v1;

do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_rankings_v1(); end if;
end $$;
