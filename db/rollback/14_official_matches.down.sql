-- Retrait de 14, à vide uniquement, sans CASCADE. Restaure les contrats de 04, 10 et 11.
lock table bcr_app.match_reports,bcr_app.discipline_labels in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.match_reports) or exists(select from bcr_app.discipline_labels)
  then raise exception 'Signalements ou classements présents. Retrait refusé.' using errcode='55000'; end if;
end $$;

-- Contrats antérieurs, sans la classification. Les signatures ne changent pas.
create or replace function public.bcr_matches_v1(p_player text,p_limit int default 25,p_offset int default 0,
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

create or replace function public.bcr_event_matches_v1(p_event uuid,p_day date default null,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_event is null or p_limit is null or p_limit not between 1 and 50
    or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by day,match),'[]') into result from (
    select s.jour as day,s.rencontre as match,min(s.discipline) as discipline,
      jsonb_agg(jsonb_build_object('id_bcr',s.player,'name',d.nom,'side',s.side,'won',s.won)
        order by s.side,s.position_in_side) as players
    from bcr_stats.seats_v1 s join bcr_app.directory d on d.id_bcr=s.player
    where s.tournoi=p_event and (p_day is null or s.jour=p_day)
    group by s.jour,s.rencontre order by s.jour,s.rencontre limit p_limit offset p_offset
  ) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create or replace function public.bcr_profile_timeline_v1(
  p_player text,p_limit integer default 20,p_offset integer default 0,p_snapshot timestamptz default null
) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; entries jsonb;
begin
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000
    or (p_offset>0 and p_snapshot is null) then return bcr_app.profile_error('invalid_input'); end if;
  if not exists(select from bcr_app.directory where id_bcr=p_player) then return bcr_app.profile_error('unavailable'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  if p_snapshot is not null and p_snapshot is distinct from stamp then return bcr_app.profile_error('conflict'); end if;
  with feed as (
    select jour d, 'match' kind,tournoi::text ref,rencontre item,
      jsonb_build_object('type','match','day',jour,'tournament',tournoi,'discipline',discipline,
        'won',won,'side',side,'games',games) payload
    from bcr_stats.seats_v1 where player=p_player
    union all
    select period_start,'rating',pool,'',
      jsonb_build_object('type','rating','week',period_start,'pool',pool,
        'rating',round(rating::numeric,1),'uncertainty',round(rd::numeric,1),'played',played)
    from bcr_stats.ratings_v1 where player=p_player
  )
  select coalesce(jsonb_agg(payload order by d desc,kind,ref,item),'[]') into entries from
    (select * from feed order by d desc,kind,ref,item limit p_limit+1 offset p_offset) q;
  return jsonb_build_object('ok',true,'snapshot',stamp,'id_bcr',p_player,
    'items',case when jsonb_array_length(entries)>p_limit then entries-p_limit else entries end,
    'next_offset',case when jsonb_array_length(entries)>p_limit then p_offset+p_limit end);
end $$;

revoke execute on function public.bcr_matches_v1(text,int,int,timestamptz,text),
  public.bcr_event_matches_v1(uuid,date,integer,integer),
  public.bcr_find_events_v1(text,integer,integer) from anon;

drop function public.bcr_match_v1(uuid,date,text),
  public.bcr_match_report_v1(uuid,date,text,text,text,text),
  public.bcr_match_report_withdraw_v1(uuid),
  public.bcr_my_match_reports_v1(integer,integer),
  public.bcr_admin_match_reports_v1(text,integer,integer),
  public.bcr_admin_review_match_report_v1(uuid,text,text),
  public.bcr_admin_disciplines_v1(boolean,integer,integer),
  public.bcr_admin_set_discipline_v1(text,text,text,text),
  bcr_app.discipline_v1(text,integer),bcr_app.discipline_rule(text),
  bcr_app.match_error(text),bcr_app.clean_note(text);
drop table bcr_app.match_reports,bcr_app.discipline_labels;
