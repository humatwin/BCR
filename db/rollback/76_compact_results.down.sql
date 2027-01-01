-- Retrait de 76 : lectures d'avant et arrêt des trois tâches. Une transaction. Rien à recalculer.
-- Les tournois déjà compactés gardent leurs places, cotes et historique (75), mais leurs matchs non publiés (forfaits, identités
-- en attente) et leurs tours ne s'affichent plus dans la page du tournoi : l'archive les garde.
do $$ begin
  if to_regclass('bcr_archive.compacted') is null then raise exception '76 n''est pas installée' using errcode='55000'; end if;
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobname) from cron.job where jobname ~ '^bcr-(staging-)?archive(-semaine|-compactage)?$';
  end if;
end $$;
CREATE OR REPLACE FUNCTION bcr_app.day_items(p_event uuid, p_day date)
 RETURNS TABLE(match text, status text, discipline text, round text, slot text, per_side integer, observed_at timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
  with obs as (
    select distinct on (ref) ref,etat,recu,detail,bool_or(etat='intégré') over (partition by ref) ever
    from bcr_actif.observations where tid=p_event and j=p_day order by ref,recu desc,version desc
  ), pub as (
    select rencontre,min(discipline) discipline,max(jsonb_array_length(roster))/2 per_side
    from bcr_stats.seats_v1 where tournoi=p_event and jour=p_day group by rencontre
  )
  select coalesce(p.rencontre,'off-'||o.ref),
    bcr_app.source_status(p.rencontre is not null,coalesce(o.ever,false),o.etat),
    coalesce(p.discipline,left(o.detail->>'tableau',200)),left(o.detail->>'tour',100),left(o.detail->>'bloc',100),
    coalesce(p.per_side,case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')/2 end),
    o.recu
  from obs o full join pub p on p.rencontre='off-'||o.ref
  -- 66 : journée passée, case d'horaire jamais jouée sous cette forme ou équipe incomplète : pas un match.
  where p.rencontre is not null or p_day>=(now() at time zone 'America/Toronto')::date
    or not (o.etat='sans gagnant' and not o.ever
      or case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')<2
        or bcr_actif.equipe_seule(p_event,o.detail->>'tableau',jsonb_array_length(o.detail->'membres')) else false end)
$function$;

CREATE OR REPLACE FUNCTION bcr_app.event_draw_matches(p_event uuid)
 RETURNS TABLE(draw text, jour date, rencontre text, per_side integer, round_label text, games jsonb, winner text, sides jsonb)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
  with m as materialized (
    select s.jour,s.rencontre,min(s.discipline) draw,min(s.roster::text)::jsonb roster,min(s.games::text)::jsonb games,
      bool_or(s.won) filter (where s.side='A') a_won
    from bcr_stats.seats_v1 s where s.tournoi=p_event group by s.jour,s.rencontre),
  seat as materialized (
    select m.jour,m.rencontre,r.i,r.id,case when r.i<=jsonb_array_length(m.roster)/2 then 'A' else 'B' end side
    from m cross join lateral jsonb_array_elements_text(m.roster) with ordinality r(id,i)),
  names as materialized (
    select d.id_bcr,d.nom from bcr_app.directory d where d.id_bcr in (select distinct id from seat)),
  side as (
    select x.jour,x.rencontre,jsonb_object_agg(x.side,x.players) sides from (
      select s.jour,s.rencontre,s.side,
        jsonb_agg(case when n.id_bcr is null then jsonb_build_object('id_bcr',null,'name',null,'hidden',true)
          else jsonb_build_object('id_bcr',n.id_bcr,'name',n.nom) end order by s.i) players
      from seat s left join names n on n.id_bcr=s.id group by s.jour,s.rencontre,s.side) x
    group by x.jour,x.rencontre),
  obs as (
    select distinct on (o.j,o.ref) o.j,'off-'||o.ref rencontre,o.detail->>'tour' tour
    from bcr_actif.observations o where o.tid=p_event order by o.j,o.ref,o.recu desc)
  select m.draw,m.jour,m.rencontre,jsonb_array_length(m.roster)/2,o.tour,m.games,
    case when m.a_won then 'A' else 'B' end,sd.sides
  from m join side sd using(jour,rencontre)
  left join obs o on o.j=m.jour and o.rencontre=m.rencontre $function$;

CREATE OR REPLACE FUNCTION bcr_app.journal_month_matches(p_month date)
 RETURNS TABLE(tournoi uuid, jour date, rencontre text, draw text, round_label text, round_order integer, games jsonb, roster jsonb, a_won boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
  with m as materialized (
    select s.tournoi,s.jour,s.rencontre,min(s.discipline) draw,min(s.games::text)::jsonb games,
      min(s.roster::text)::jsonb roster,bool_or(s.won) filter (where s.side='A') a_won
    from bcr_stats.seats_v1 s
    where s.jour>=p_month and s.jour<(p_month+interval '1 month')::date
    group by s.tournoi,s.jour,s.rencontre),
  o as (
    select distinct on (o.tid,o.j,o.ref) o.tid,o.j,'off-'||o.ref rencontre,o.detail->>'tour' tour
    from bcr_actif.observations o
    where o.j>=p_month and o.j<(p_month+interval '1 month')::date
    order by o.tid,o.j,o.ref,o.recu desc)
  select m.tournoi,m.jour,m.rencontre,m.draw,o.tour,coalesce((bcr_app.round_info(o.tour)->>'order')::int,900),
    m.games,m.roster,m.a_won
  from m left join o on o.tid=m.tournoi and o.j=m.jour and o.rencontre=m.rencontre $function$;

CREATE OR REPLACE FUNCTION public.bcr_event_status_v1(p_event uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare title text:=bcr_app.event_title(p_event); stamp timestamptz; days jsonb;
begin
  if p_event is null then return bcr_app.safety_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select coalesce(jsonb_agg(jsonb_build_object('day',d,'collection',bcr_app.day_collection(p_event,d),'counts',
      (select jsonb_build_object(
        'validated',count(*) filter(where status='validated'),
        'correction_pending',count(*) filter(where status='correction_pending'),
        'pending',count(*) filter(where status='pending'),
        'no_result',count(*) filter(where status='no_result'),
        'special',count(*) filter(where status='special'))
       from bcr_app.day_items(p_event,d))) order by d),'[]') into days
  from (select j d from bcr_actif.journees where tid=p_event
    union select j from bcr_actif.observations where tid=p_event
    union select jour from bcr_stats.seats_v1 where tournoi=p_event) x;
  if title is null and days='[]'::jsonb then return bcr_app.safety_error('event_unavailable'); end if;
  return jsonb_build_object('ok',true,'snapshot',stamp,'event',jsonb_build_object('id',p_event,'title',title),'days',days);
end $function$;

CREATE OR REPLACE FUNCTION bcr_app.media_attribute(account uuid, p_media uuid, p_players text[], p_event uuid, p_day date, p_match text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare f bcr_app.media_files; m bcr_app.media; before_value jsonb; after_value jsonb;
begin
  if p_media is null or p_players is null or cardinality(p_players)>4 or array_position(p_players,null) is not null
    or (select count(distinct p) from unnest(p_players) p)<>cardinality(p_players)
    or (p_day is null)<>(p_match is null) or (p_day is not null and p_event is null)
    or (p_match is not null and (length(p_match) not between 1 and 100 or cardinality(p_players)=0))
    then return bcr_app.media_error('invalid_input'); end if;
  select x.* into f from bcr_app.media_files x join bcr_app.media y using(media_id)
    where x.media_id=p_media and y.author_id=account and y.author_role='photographer'
      and x.use_case in ('portfolio','player') and x.state<>'deleting' for update of x;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  select * into m from bcr_app.media where media_id=p_media;
  if not bcr_app.media_allowed(account,m.author_role,m.contract_version) or f.suspended_at is not null
    then return bcr_app.auth_error('role_denied'); end if;
  if f.use_case='player' and cardinality(p_players)=0 then return bcr_app.media_error('invalid_input'); end if;
  if exists(select from unnest(p_players) p where not exists(select from bcr_app.directory where id_bcr=p)
      or exists(select from bcr_app.media_tag_blocks b where b.media_id=p_media and b.id_bcr=p))
    then return bcr_app.media_error('player_unavailable'); end if;
  if p_event is not null and not bcr_app.ensure_event(p_event) then return bcr_app.media_error('event_unavailable'); end if;
  if p_match is not null and exists(select from unnest(p_players) p where not exists(
      select from bcr_stats.seats_v1 s join bcr_actif.participations a
        on a.tournoi=s.tournoi and a.jour=s.jour and a.rencontre=s.rencontre and a.id_bcr=s.player
      where s.tournoi=p_event and s.jour=p_day and s.rencontre=p_match and s.player=p))
    then return bcr_app.media_error('match_mismatch'); end if;
  before_value:=bcr_app.media_attribution(p_media);
  delete from bcr_app.media_players where media_id=p_media and not (id_bcr=any(p_players));
  update bcr_app.media_players set event_id=null,jour=null,rencontre=null
    where media_id=p_media and (event_id,jour,rencontre) is distinct from (p_event,p_day,p_match);
  update bcr_app.media set event_id=p_event where media_id=p_media and event_id is distinct from p_event;
  insert into bcr_app.media_players(media_id,id_bcr,event_id,jour,rencontre)
    select p_media,p,case when p_match is not null then p_event end,p_day,p_match from unnest(p_players) p
  on conflict(media_id,id_bcr) do update set event_id=excluded.event_id,jour=excluded.jour,rencontre=excluded.rencontre;
  after_value:=bcr_app.media_attribution(p_media);
  if after_value is distinct from before_value then
    perform bcr_app.log_media(p_media,account,'author','attribute',jsonb_build_object(
      'event',p_event,'day',p_day,'match',p_match,'players',to_jsonb(p_players)));
  end if;
  return jsonb_build_object('ok',true,'media_id',p_media)||after_value;
end $function$;

CREATE OR REPLACE FUNCTION bcr_app.player_prominence(p_player text, p_since date)
 RETURNS TABLE(score double precision, best_rating double precision, best_pool text, tournaments integer)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select r.prudent+10*least(t.n,10), r.rating, r.pool, t.n
  from (select count(distinct tournoi)::int n from bcr_actif.participations
          where id_bcr=p_player and jour>=p_since) t
  left join lateral (select rating-rd prudent,rating,pool from bcr_app.ratings
          where id_bcr=p_player order by rating-rd desc,pool limit 1) r on true
$function$;

drop function bcr_archive.compact(int);
drop function bcr_archive.day_log(uuid,date,date);
drop table bcr_archive.compacted;
