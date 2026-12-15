-- 14 • Matchs officiels (étape 8). Une transaction après 13.
-- Les matchs proviennent uniquement de tournamentsoftware (décision du propriétaire, 2026-12-15).
-- Aucun score n'est saisi par un joueur. Aucune donnée sportive n'est modifiée ici.
do $$ begin
  if to_regprocedure('public.bcr_media_public_v1(uuid,text)') is null
  then raise exception 'La migration 13 doit être installée avant 14' using errcode='55000'; end if;
  if to_regclass('bcr_app.discipline_labels') is not null
  then raise exception '14 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Simple, double ou mixte. Le libellé brut de la source reste la référence.
-- Correction manuelle d'un libellé par l'administrateur. Elle prime sur la règle.
create table bcr_app.discipline_labels (
  label text primary key check(length(label) between 1 and 200),
  kind text not null check(kind in ('singles','doubles','mixed')),
  gender text check(gender in ('men','women','mixed')),
  age text check(age ~ '^[UO][0-9]{1,2}$'),
  decided_by uuid not null references bcr_app.users,
  decided_at timestamptz not null default clock_timestamp(),
  check(kind<>'mixed' or gender is null or gender='mixed')
);
alter table bcr_app.discipline_labels enable row level security;
revoke all on bcr_app.discipline_labels from public,anon,authenticated,service_role;

-- Règle prudente sur les codes usuels. Québec : SM/SH simple messieurs, SD simple dames,
-- DM/DH double messieurs (et non mixte), DD double dames, MX/DX double mixte.
-- Anglais : MS/WS/BS/GS, MD/WD/BD/GD, XD. Un libellé inconnu reste à classer, sans deviner.
create function bcr_app.discipline_rule(label text) returns jsonb
language plpgsql immutable parallel safe set search_path=pg_catalog as $$
declare
  n text:=translate(upper(btrim(coalesce(label,''))),'ÉÈÊËÀÂÄÎÏÔÖÛÙÜÇ','EEEEAAAIIOOUUUC');
  code text; kind text; gender text; age text;
begin
  if n='' then return null; end if;
  -- Mots complets d'abord, puis code isolé, suivi au plus d'un niveau, d'un âge ou d'un séparateur.
  if n ~ '\m(MIXED|MIXTES?)\M' then kind:='mixed';
  elsif n ~ '\m(SINGLES?|SIMPLES?)\M' then kind:='singles';
  elsif n ~ '\mDOUBLES?\M' then kind:='doubles';
  else
    code:=substring(n from '(?:^|[^A-Z])(XD|MX|DX|MS|WS|BS|GS|SM|SH|SD|SF|SG|MD|WD|BD|GD|DM|DH|DD|DF|DG)(?:[A-E]|OPEN|[UO]? ?[0-9]{1,2})?(?:$|[^A-Z])');
    if code is null then return null; end if;
    kind:=case when code in ('XD','MX','DX') then 'mixed'
      when code in ('MS','WS','BS','GS','SM','SH','SD','SF','SG') then 'singles' else 'doubles' end;
  end if;
  if kind='mixed' then gender:='mixed';
  elsif code in ('MS','BS','SM','SH','SG','MD','BD','DM','DH','DG')
     or n ~ '\m(MEN|MENS|HOMMES|MESSIEURS|BOYS|GARCONS)\M' then gender:='men';
  elsif code in ('WS','GS','SD','SF','WD','GD','DD','DF')
     or n ~ '\m(WOMEN|WOMENS|DAMES|FEMMES|GIRLS|FILLES)\M' then gender:='women';
  end if;
  age:=replace(substring(n from '\m([UO] ?[0-9]{1,2})\M'),' ','');
  if age is null then age:='U'||substring(n from '\mMOINS DE ([0-9]{1,2}) ANS\M'); end if;
  return jsonb_build_object('kind',kind,'gender',gender,'age',age);
end $$;

-- Classement effectif. Le nombre de joueurs par côté doit concorder, sinon à classer.
create function bcr_app.discipline_v1(label text, per_side integer) returns jsonb
language plpgsql stable parallel safe set search_path=pg_catalog as $$
declare o bcr_app.discipline_labels; r jsonb; src text:='rule';
begin
  select * into o from bcr_app.discipline_labels where discipline_labels.label=discipline_v1.label;
  if found then r:=jsonb_build_object('kind',o.kind,'gender',o.gender,'age',o.age); src:='admin';
  else r:=bcr_app.discipline_rule(label); end if;
  if r is null or per_side is null or per_side not in (1,2) or (r->>'kind'='singles')<>(per_side=1) then
    return jsonb_build_object('kind',null,'gender',null,'age',null,'classified_by',null);
  end if;
  return r||jsonb_build_object('classified_by',src);
end $$;

-- 2. Signalements d'erreur par le titulaire d'une fiche. Aucune donnée sportive n'est modifiée.
create table bcr_app.match_reports (
  report_id uuid primary key default gen_random_uuid(),
  tournoi uuid not null, jour date not null, rencontre text not null check(length(rencontre) between 1 and 200),
  id_bcr text not null references bcr_actif.registre,
  user_id uuid not null references bcr_app.users,
  reason text not null check(reason in ('not_me','wrong_score','wrong_players','other')),
  note text check(length(note) between 1 and 500),
  status text not null default 'open' check(status in ('open','withdrawn','confirmed','rejected')),
  created_at timestamptz not null default clock_timestamp(),
  decided_at timestamptz,
  decided_by uuid references bcr_app.users,
  decision_note text check(length(decision_note) between 1 and 500),
  check((status in ('open','withdrawn'))=(decided_by is null)),
  check((status='open')=(decided_at is null)),
  check(decided_by is distinct from user_id)
);
create unique index one_open_report on bcr_app.match_reports(tournoi,jour,rencontre,id_bcr) where status='open';
create index open_reports on bcr_app.match_reports(created_at,report_id) where status='open';
create index reports_by_user on bcr_app.match_reports(user_id,created_at desc);
create index reports_by_player on bcr_app.match_reports(id_bcr);
alter table bcr_app.match_reports enable row level security;
revoke all on bcr_app.match_reports from public,anon,authenticated,service_role;

create function bcr_app.match_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('match_unavailable','Match introuvable ou non validé.','Match not found or not validated.'),
    ('not_in_match','Cette fiche n''a pas disputé ce match ou ne t''appartient pas.','This profile did not play this match or is not yours.'),
    ('too_many_reports','Tu as déjà dix signalements en attente.','You already have ten pending reports.'),
    ('report_closed','Ce signalement est déjà traité.','This report is already closed.'),
    ('conflict','Les données ont changé. Actualise la page.','The data changed. Refresh and try again.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Texte libre facultatif : une ligne de 500 caractères au plus, sans caractère de contrôle.
create function bcr_app.clean_note(note text) returns text
language sql immutable set search_path=pg_catalog as $$
  select nullif(btrim(note),'') where note is null or (length(btrim(note))<=500 and note !~ '[[:cntrl:]]')
$$;

-- 3. Fiche d'un match validé, ouverte aux invités. Une fiche suspendue reste masquée.
create function public.bcr_match_v1(p_event uuid,p_day date,p_match text)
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

-- 4. Contrats existants enrichis de la classification. Champs ajoutés, signatures conservées.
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
    side,position_in_side,roster,games,won,partner,opponents,
    bcr_app.discipline_v1(discipline,jsonb_array_length(roster)/2) classification
  from bcr_stats.seats_v1 where player=p_player and (p_discipline is null or discipline=p_discipline)
  order by jour desc,tournoi desc,rencontre desc limit p_limit+1 offset p_offset
 )
 select jsonb_build_object('player',p_player,'snapshot',stamp,
   'next_offset',case when count(*)>p_limit then p_offset+p_limit end,
   'items',coalesce((jsonb_agg((to_jsonb(page)-'classification')||classification
      order by day desc,tournament desc,match_key desc) - p_limit),'[]'))
 from page);
end $$;

create or replace function public.bcr_event_matches_v1(p_event uuid,p_day date default null,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if p_event is null or p_limit is null or p_limit not between 1 and 50
    or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.media_error('invalid_input'); end if;
  select coalesce(jsonb_agg((to_jsonb(x)||bcr_app.discipline_v1(x.discipline,x.per_side))-'per_side'
    order by day,match),'[]') into result from (
    select s.jour as day,s.rencontre as match,min(s.discipline) as discipline,
      max(jsonb_array_length(s.roster))/2 as per_side,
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

-- 5. Signaler une erreur sur un de ses matchs. Répétition : même dossier.
create function public.bcr_match_report_v1(
  p_event uuid,p_day date,p_match text,p_player text,p_reason text,p_note text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.athlete(); existing uuid; created uuid; clean text:=bcr_app.clean_note(p_note);
begin
  if account is null then return bcr_app.match_error('role_denied'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.match_error('rate_limited'); end if;
  if p_event is null or p_day is null or p_match is null or length(p_match) not between 1 and 200
    or p_player is null or p_reason is null or p_reason not in ('not_me','wrong_score','wrong_players','other')
    or (p_note is not null and clean is null and btrim(p_note)<>'') or (p_reason='other' and clean is null)
    then return bcr_app.match_error('invalid_input'); end if;
  -- Verrou du compte : le plafond de dossiers ouverts reste exact sous concurrence.
  perform from bcr_app.users where user_id=account for update;
  if bcr_app.profile_owner(p_player) is distinct from account
    or not exists(select from bcr_stats.seats_v1 where player=p_player and tournoi=p_event and jour=p_day and rencontre=p_match)
    then return bcr_app.match_error('not_in_match'); end if;
  select report_id into existing from bcr_app.match_reports
    where (tournoi,jour,rencontre,id_bcr)=(p_event,p_day,p_match,p_player) and status='open';
  if found then return jsonb_build_object('ok',true,'report_id',existing,'status','open'); end if;
  if (select count(*) from bcr_app.match_reports where user_id=account and status='open')>=10
    then return bcr_app.match_error('too_many_reports'); end if;
  insert into bcr_app.match_reports(tournoi,jour,rencontre,id_bcr,user_id,reason,note)
    values(p_event,p_day,p_match,p_player,account,p_reason,clean)
    on conflict(tournoi,jour,rencontre,id_bcr) where status='open' do nothing returning report_id into created;
  if created is null then
    select report_id into created from bcr_app.match_reports
      where (tournoi,jour,rencontre,id_bcr)=(p_event,p_day,p_match,p_player) and status='open';
  end if;
  return jsonb_build_object('ok',true,'report_id',created,'status','open');
end $$;

create function public.bcr_match_report_withdraw_v1(p_report uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); r bcr_app.match_reports;
begin
  if account is null then return bcr_app.match_error('session_required'); end if;
  if not bcr_app.profile_rate(account) then return bcr_app.match_error('rate_limited'); end if;
  select * into r from bcr_app.match_reports where report_id=p_report and user_id=account for update;
  if not found then return bcr_app.match_error('invalid_input'); end if;
  if r.status='withdrawn' then return jsonb_build_object('ok',true,'report_id',r.report_id,'status','withdrawn'); end if;
  if r.status<>'open' then return bcr_app.match_error('report_closed'); end if;
  update bcr_app.match_reports set status='withdrawn',decided_at=clock_timestamp() where report_id=p_report;
  return jsonb_build_object('ok',true,'report_id',p_report,'status','withdrawn');
end $$;

create function public.bcr_my_match_reports_v1(p_limit int default 20,p_offset int default 0)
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

-- 6. Administration : file des signalements, décision tracée, classement des libellés.
create function public.bcr_admin_match_reports_v1(p_status text default 'open',p_limit int default 25,p_offset int default 0)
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

create function public.bcr_admin_review_match_report_v1(p_report uuid,p_action text,p_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); r bcr_app.match_reports; clean text:=bcr_app.clean_note(p_note);
  outcome text:=case p_action when 'confirm' then 'confirmed' when 'reject' then 'rejected' end;
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if outcome is null or (p_note is not null and clean is null and btrim(p_note)<>'')
    then return bcr_app.match_error('invalid_input'); end if;
  select * into r from bcr_app.match_reports where report_id=p_report for update;
  if not found then return bcr_app.match_error('invalid_input'); end if;
  if r.user_id=account then return bcr_app.match_error('role_denied'); end if;
  if r.status=outcome then return jsonb_build_object('ok',true,'report_id',p_report,'status',outcome); end if;
  if r.status<>'open' then return bcr_app.match_error('report_closed'); end if;
  update bcr_app.match_reports set status=outcome,decided_at=clock_timestamp(),decided_by=account,decision_note=clean
    where report_id=p_report;
  return jsonb_build_object('ok',true,'report_id',p_report,'status',outcome);
end $$;

create function public.bcr_admin_disciplines_v1(p_unclassified boolean default true,p_limit int default 50,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if p_unclassified is null or p_limit is null or p_limit not between 1 and 100
    or p_offset is null or p_offset not between 0 and 10000 then return bcr_app.match_error('invalid_input'); end if;
  select coalesce(jsonb_agg((to_jsonb(x)-'c')||c order by matches desc,label,per_side),'[]') into result from (
    select label,per_side,matches,bcr_app.discipline_v1(label,per_side) c from (
      select discipline label,jsonb_array_length(roster)/2 per_side,count(distinct (tournoi,jour,rencontre)) matches
      from bcr_stats.seats_v1 group by 1,2) g
    where not p_unclassified or bcr_app.discipline_v1(label,per_side)->>'kind' is null
    order by matches desc,label,per_side limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

create function public.bcr_admin_set_discipline_v1(p_label text,p_kind text,p_gender text default null,p_age text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if p_label is null or length(p_label) not between 1 and 200
    or (p_kind is not null and p_kind not in ('singles','doubles','mixed'))
    or (p_gender is not null and p_gender not in ('men','women','mixed'))
    or (p_age is not null and p_age !~ '^[UO][0-9]{1,2}$')
    or (p_kind='mixed' and p_gender is not null and p_gender<>'mixed')
    or (p_kind is null and (p_gender is not null or p_age is not null))
    then return bcr_app.match_error('invalid_input'); end if;
  -- Sans type : retour à la règle automatique.
  if p_kind is null then
    delete from bcr_app.discipline_labels where label=p_label;
  else
    insert into bcr_app.discipline_labels as l(label,kind,gender,age,decided_by)
      values(p_label,p_kind,case when p_kind='mixed' then 'mixed' else p_gender end,p_age,account)
    on conflict(label) do update set kind=excluded.kind,gender=excluded.gender,age=excluded.age,
      decided_by=excluded.decided_by,decided_at=clock_timestamp();
  end if;
  return jsonb_build_object('ok',true,'label',p_label,'kind',p_kind);
end $$;

-- 7. Privilèges. Les lectures de matchs et de tournois sont ouvertes aux invités.
revoke all on function bcr_app.discipline_rule(text),bcr_app.discipline_v1(text,integer),
  bcr_app.match_error(text),bcr_app.clean_note(text),
  public.bcr_match_v1(uuid,date,text),
  public.bcr_match_report_v1(uuid,date,text,text,text,text),
  public.bcr_match_report_withdraw_v1(uuid),
  public.bcr_my_match_reports_v1(integer,integer),
  public.bcr_admin_match_reports_v1(text,integer,integer),
  public.bcr_admin_review_match_report_v1(uuid,text,text),
  public.bcr_admin_disciplines_v1(boolean,integer,integer),
  public.bcr_admin_set_discipline_v1(text,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_match_v1(uuid,date,text),
  public.bcr_matches_v1(text,int,int,timestamptz,text),
  public.bcr_event_matches_v1(uuid,date,integer,integer),
  public.bcr_find_events_v1(text,integer,integer) to anon,authenticated;
grant execute on function public.bcr_match_report_v1(uuid,date,text,text,text,text),
  public.bcr_match_report_withdraw_v1(uuid),
  public.bcr_my_match_reports_v1(integer,integer),
  public.bcr_admin_match_reports_v1(text,integer,integer),
  public.bcr_admin_review_match_report_v1(uuid,text,text),
  public.bcr_admin_disciplines_v1(boolean,integer,integer),
  public.bcr_admin_set_discipline_v1(text,text,text,text) to authenticated;
