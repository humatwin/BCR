-- Keep roster and score from the same publication as summary and rating data.
alter table bcr_stats.seats_v1 add column roster jsonb, add column games jsonb,
 add column side text, add column position_in_side smallint;
create or replace function bcr_stats.refresh_seats_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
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
end $$;

-- Rebuild existing staging snapshots only. Empty installations stay unpublished.
do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_v1(); end if;
end $$;
alter table bcr_stats.seats_v1 alter roster set not null, alter games set not null,
 alter side set not null, alter position_in_side set not null;

create function bcr_stats.check_player_v1(id text) returns void
language plpgsql immutable set search_path=pg_catalog as $$
begin
 if id is null or length(id)<>40 or id !~ '^BCR-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 then raise exception 'Invalid BCR player ID' using errcode='22023'; end if;
end $$;

create function bcr_stats.page_v1(p_player text,p_limit int,p_offset int,p_snapshot timestamptz)
returns timestamptz language plpgsql stable set search_path=pg_catalog as $$
declare stamp timestamptz;
begin
 perform bcr_stats.check_player_v1(p_player);
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 1000000
    or (p_offset>0 and p_snapshot is null) then
  raise exception 'Invalid page or missing snapshot' using errcode='22023';
 end if;
 select refreshed_at into stamp from bcr_stats.snapshot_v1;
 if p_snapshot is not null and stamp is distinct from p_snapshot
 then raise exception 'Snapshot changed. Restart pagination.' using errcode='PT409'; end if;
 return stamp;
end $$;

create function public.bcr_player_stats_v1(p_player text,p_discipline text default null,
 p_partner text default null,p_opponent text default null,p_from date default null,p_to date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog set timezone='UTC' as $$
declare stamp timestamptz;
begin
 perform bcr_stats.check_player_v1(p_player);
 if p_partner is not null then perform bcr_stats.check_player_v1(p_partner); end if;
 if p_opponent is not null then perform bcr_stats.check_player_v1(p_opponent); end if;
 if p_from>p_to or p_partner=p_player or p_opponent=p_player or p_partner=p_opponent
 or btrim(p_discipline)='' or length(p_discipline)>200
 then raise exception 'Invalid player, date or discipline filters' using errcode='22023'; end if;
 select refreshed_at into stamp from bcr_stats.snapshot_v1;
 return jsonb_build_object('player',p_player,'snapshot',stamp,'stats',
  bcr_stats.summary_v1(p_player,p_discipline,p_partner,p_opponent,p_from,p_to));
end $$;

create function public.bcr_matches_v1(p_player text,p_limit int default 25,p_offset int default 0,
 p_snapshot timestamptz default null,p_discipline text default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog set timezone='UTC' as $$
declare stamp timestamptz;
begin
 stamp:=bcr_stats.page_v1(p_player,p_limit,p_offset,p_snapshot);
 if btrim(p_discipline)='' or length(p_discipline)>200
 then raise exception 'Invalid discipline' using errcode='22023'; end if;
 return (
 with page as (
  select jour as day,tournoi as tournament,rencontre as match_key,discipline,origine as source,
    side,position_in_side,roster,games,won,partner,opponents
  from bcr_stats.seats_v1 where player=p_player and (p_discipline is null or discipline=p_discipline)
  order by jour desc,tournoi desc,rencontre desc limit p_limit+1 offset p_offset
 )
 select jsonb_build_object('player',p_player,'snapshot',stamp,
   'next_offset',case when count(*)>p_limit then p_offset+p_limit end,
   'items',coalesce((jsonb_agg(page order by day desc,tournament desc,match_key desc) - p_limit),'[]'))
 from page);
end $$;

create function public.bcr_ratings_v1(p_player text,p_pool text,
 p_limit int default 25,p_offset int default 0,p_snapshot timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog set timezone='UTC' as $$
declare stamp timestamptz;
begin
 stamp:=bcr_stats.page_v1(p_player,p_limit,p_offset,p_snapshot);
 if p_pool is null or p_pool not in ('singles','doubles')
 then raise exception 'Invalid pool' using errcode='22023'; end if;
 return (
 with page as (
  select period_start,round(rating::numeric,2) rating,round(rd::numeric,2) rd,
         round(sigma::numeric,8) volatility,played,total
  from bcr_stats.ratings_v1 where player=p_player and pool=p_pool
  order by period_start desc limit p_limit+1 offset p_offset
 )
 select jsonb_build_object('player',p_player,'snapshot',stamp,'pool',p_pool,'version','bcr-glicko2-v1',
    'next_offset',case when count(*)>p_limit then p_offset+p_limit end,
    'items',coalesce((jsonb_agg(page order by period_start desc) - p_limit),'[]'))
 from page);
end $$;

revoke all on all functions in schema bcr_stats from public,anon,authenticated;
revoke all on function public.bcr_player_stats_v1(text,text,text,text,date,date) from public,anon,authenticated;
grant execute on function public.bcr_player_stats_v1(text,text,text,text,date,date) to authenticated;
revoke all on function public.bcr_matches_v1(text,int,int,timestamptz,text) from public,anon,authenticated;
grant execute on function public.bcr_matches_v1(text,int,int,timestamptz,text) to authenticated;
revoke all on function public.bcr_ratings_v1(text,text,int,int,timestamptz) from public,anon,authenticated;
grant execute on function public.bcr_ratings_v1(text,text,int,int,timestamptz) to authenticated;
