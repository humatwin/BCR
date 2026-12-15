-- Retrait de 15, à vide uniquement, sans CASCADE. Restaure les contrats de 10 et 14.
-- Le droit d'exécution de public.rls_auto_enable() n'est pas rendu aux clients : il ne leur servait à rien.
lock table bcr_app.claim_failures,bcr_app.account_suspensions in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.claim_failures) or exists(select from bcr_app.account_suspensions)
  then raise exception 'Échecs d''association ou suspensions présents. Retrait refusé.' using errcode='55000'; end if;
end $$;

create or replace function public.bcr_match_v1(p_event uuid,p_day date,p_match text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare stamp timestamptz; seats jsonb; head record; title text; round_label text;
begin
  if p_event is null or p_day is null or p_match is null or length(p_match) not between 1 and 200
    then return bcr_app.match_error('invalid_input'); end if;
  select refreshed_at into stamp from bcr_stats.snapshot_v1 where singleton;
  select s.discipline,s.origine,s.games,s.roster,
      jsonb_array_length(s.roster)/2 per_side,
      bool_or(s.won) filter(where s.side='A') a_won
    into head from bcr_stats.seats_v1 s
    where s.tournoi=p_event and s.jour=p_day and s.rencontre=p_match
    group by s.discipline,s.origine,s.games,s.roster;
  if not found then return bcr_app.match_error('match_unavailable'); end if;
  -- Ordre de la source conservé : côté A puis B, position dans le côté.
  select jsonb_object_agg(side,players) into seats from (
    select case when i<=head.per_side then 'A' else 'B' end side,
      jsonb_agg(case when d.id_bcr is null then jsonb_build_object('id_bcr',null,'name',null,'hidden',true)
        else jsonb_build_object('id_bcr',d.id_bcr,'name',d.nom) end order by i) players
    from jsonb_array_elements_text(head.roster) with ordinality r(id,i)
    left join bcr_app.directory d on d.id_bcr=r.id
    group by 1) x;
  select btrim(t.title) into title from bcr_sync.tournaments t where t.tid=p_event order by t.batch desc limit 1;
  select m.tour into round_label from bcr_actif.matchs_lies m
    where m.tournoi=p_event and m.jour=p_day and m.rencontre=p_match limit 1;
  return jsonb_build_object('ok',true,'snapshot',stamp,
    'event',jsonb_build_object('id',p_event,'title',title),'day',p_day,'match',p_match,
    'discipline',head.discipline)
    ||bcr_app.discipline_v1(head.discipline,head.per_side)
    ||jsonb_build_object('round',round_label,'source',head.origine,
      'winner',case when head.a_won then 'A' else 'B' end,'games',head.games,'sides',seats);
end $$;

create or replace function public.bcr_my_match_reports_v1(p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb;
begin
  if account is null then return bcr_app.match_error('session_required'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.match_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by created_at desc,report_id),'[]') into result from (
    select report_id,tournoi as event,jour as day,rencontre as match,id_bcr,reason,note,status,
      created_at,decided_at,decision_note
    from bcr_app.match_reports where user_id=account
    order by created_at desc,report_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create or replace function public.bcr_admin_match_reports_v1(p_status text default 'open',p_limit int default 25,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if p_status is null or p_status not in ('open','withdrawn','confirmed','rejected')
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.match_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by created_at,report_id),'[]') into result from (
    select r.report_id,r.tournoi as event,r.jour as day,r.rencontre as match,r.id_bcr,g.nom as name,
      r.user_id,r.reason,r.note,r.status,r.created_at,r.decided_at,r.decided_by,r.decision_note,
      exists(select from bcr_stats.seats_v1 s where s.player=r.id_bcr and s.tournoi=r.tournoi
        and s.jour=r.jour and s.rencontre=r.rencontre) as still_published
    from bcr_app.match_reports r join bcr_actif.registre g using(id_bcr)
    where r.status=p_status order by r.created_at,r.report_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create or replace function public.bcr_claim_profile_v1(p_name text,p_member text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.athlete(); code text:=upper(btrim(p_member)); canonical text;
  target text; saved text; state text; denied jsonb:=bcr_app.profile_error('unavailable');
begin
  if account is null then return bcr_app.profile_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.profile_error('rate_limited'); end if;
  if code is null or code !~ '^[A-Z]{2,3}[0-9]{1,12}$' or p_name is null
     or length(btrim(p_name)) not between 2 and 150 or p_name~'[[:cntrl:]<>]' then return denied; end if;
  canonical:=bcr_actif.nom_cle(p_name);
  select r.id_bcr,r.nom into target,saved from bcr_actif.registre r
    where r.cle_interne='member|'||code for update;
  if not found or nullif(canonical,'') is null or canonical is distinct from bcr_actif.nom_cle(saved)
    or not exists(select from bcr_app.directory where id_bcr=target) then return denied; end if;
  select status into state from bcr_app.current_links where user_id=account and id_bcr=target;
  if not found then
    -- Une dissociation ne réouvre jamais une course au premier inscrit.
    if exists(select from bcr_app.player_claims where id_bcr=target and status in ('withdrawn','revoked'))
       or exists(select from bcr_sync.current_abc where member_no=code
          and nullif(btrim(full_name),'') is not null and bcr_actif.nom_cle(full_name)<>canonical)
       or exists(select from bcr_actif.candidats where num=code and bcr_actif.nom_cle(nom)<>canonical)
       then return denied; end if;
    begin
      insert into bcr_app.player_claims(user_id,id_bcr,status) values(account,target,'linked');
      update bcr_app.player_claims set status='rejected' where user_id=account and id_bcr=target and status='pending';
      state:='linked';
    exception when unique_violation then return denied; end;
    raise log '%',jsonb_build_object('event','bcr.profile.linked');
  end if;
  return jsonb_build_object('ok',true,'id_bcr',target,'status',state);
end $$;

drop function public.bcr_event_status_v1(uuid),public.bcr_event_day_v1(uuid,date,text,integer,integer),
  public.bcr_admin_claim_alerts_v1(integer,integer,integer),public.bcr_admin_account_suspend_v1(uuid,text,text),
  public.bcr_admin_account_suspensions_v1(uuid,integer,integer),public.bcr_account_suspension_v1(),
  bcr_app.report_source(bcr_app.match_reports),bcr_app.match_source(uuid,date,text),bcr_app.day_items(uuid,date),
  bcr_app.day_collection(uuid,date),bcr_app.event_title(uuid),bcr_app.claim_denied(uuid,text,text),
  bcr_app.claim_locked_until(uuid),bcr_app.source_status(boolean,boolean,text),bcr_app.safety_error(text);
drop table bcr_app.claim_failures,bcr_app.account_suspensions;
