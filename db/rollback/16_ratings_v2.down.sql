-- Retrait de 16, à vide uniquement (aucune décision sur les tournois), sans CASCADE.
-- Restaure l'actualisation, les vues de 06 et la chronologie de 14. Les cotes v1 n'ont jamais cessé d'être calculées.
lock table bcr_app.rating_events in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.rating_events)
  then raise exception 'Décisions sur les tournois présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;

drop function public.bcr_admin_set_rating_event_v1(uuid,text,text,text),
  public.bcr_admin_rating_events_v1(text,int,int),
  public.bcr_ratings_v2(text,text,int,int,timestamptz);

drop view bcr_app.ratings, bcr_app.rating_history;
create view bcr_app.rating_history with (security_invoker=true) as
 select player as id_bcr,pool,period_start,rating,rd,sigma,played,total,'bcr-glicko2-v1'::text as version
 from bcr_stats.ratings_v1;
create view bcr_app.ratings with (security_invoker=true) as
 select distinct on(id_bcr,pool,version) *
 from bcr_app.rating_history order by id_bcr,pool,version,period_start desc;
revoke all on bcr_app.rating_history,bcr_app.ratings from public,anon,authenticated,service_role;

drop function bcr_stats.refresh_v1();
alter function bcr_stats.refresh_core_v1() rename to refresh_v1;
drop function bcr_stats.refresh_ratings_v2(), bcr_stats.rated_seats_v2(), bcr_stats.provisional_v2(int);
drop table bcr_stats.ratings_v2;
drop function bcr_app.rating_event_v2(uuid,boolean), bcr_app.rating_body_rule(text,text);
drop table bcr_app.rating_events;

-- Chronologie de 14, périodes v1.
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
      jsonb_build_object('type','match','day',jour,'tournament',tournoi,'match',rencontre,'discipline',discipline,
        'won',won,'side',side,'games',games)
        ||(bcr_app.discipline_v1(discipline,jsonb_array_length(roster)/2)-'classified_by') payload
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
