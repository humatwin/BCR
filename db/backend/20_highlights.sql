-- 20 • Moments forts (étape 13/20). Une transaction après 19.
-- Un moment fort est un extrait vertical de l'étape 12, enrichi d'un type, d'une légende facultative
-- et des joueurs concernés. Il s'affiche à l'accueil, sur la fiche joueur, la fiche de match et la fiche
-- du tournoi. Aucun cron, webhook, fournisseur ni coût.
-- Décisions du propriétaire (2026-12-16) :
--  A. Attribution automatique à partir du match tournamentsoftware lié à l'enregistrement (1 à 4 joueurs,
--     côtés conservés). L'administrateur corrige. Le titulaire d'une fiche retire son nom, sans
--     réattribution possible ensuite. Aucune reconnaissance des visages.
--  B. La future IA (clé de service, origine system) dépose des candidats que l'administrateur approuve
--     ou écarte. Un moment créé par l'administrateur est approuvé directement. L'IA n'est pas construite.
--  C. Lecture publique vide tant que le consentement à l'image (étape 17) n'existe pas.
--  D. Types fixes et bilingues, titre généré à la lecture, légende facultative.
--  E. Aucune publication sur Instagram dans cette étape.
do $$ begin
  if to_regclass('bcr_app.video_clips') is null
  then raise exception 'La migration 19 doit être installée avant 20' using errcode='55000'; end if;
  if to_regclass('bcr_app.highlights') is not null
  then raise exception '20 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Types de moments forts. Liste fermée, libellés bilingues.
create function bcr_app.highlight_kind(k text) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select jsonb_build_object('code',t.code,'fr',t.fr,'en',t.en) from (values
    ('winner','Point gagnant','Winning shot'),
    ('rally','Échange long','Long rally'),
    ('smash','Smash','Smash'),
    ('save','Sauvetage','Great save'),
    ('match_point','Balle de match','Match point'),
    ('other','Moment fort','Highlight')
  ) t(code,fr,en) where t.code=k
$$;

-- 2. Un moment fort par extrait. Supprimé avec l'extrait (purge de l'étape 12).
-- L'événement est celui de l'enregistrement ; la rencontre (jour + clé source) est facultative.
create table bcr_app.highlights (
  clip_id uuid primary key references bcr_app.video_clips on delete cascade,
  event_id uuid not null references bcr_app.events,
  match_day date,
  match_ref text check(length(match_ref) between 1 and 200 and match_ref !~ '[[:cntrl:]]'),
  kind text not null check(bcr_app.highlight_kind(kind) is not null),
  caption text check(length(caption) between 1 and 280 and caption=btrim(caption) and caption !~ '[[:cntrl:]<>]'),
  origin text not null check(origin in ('admin','system')),
  confidence numeric(4,3) check(confidence between 0 and 1),
  submitted_by uuid references bcr_app.users,
  state text not null check(state in ('candidate','approved','discarded')),
  created_at timestamptz not null default clock_timestamp(),
  decided_at timestamptz,
  decided_by uuid references bcr_app.users,
  approved_at timestamptz,
  suspended_at timestamptz,
  check((match_day is null)=(match_ref is null)),
  check((origin='admin')=(submitted_by is not null)),
  check(origin='system' or confidence is null),
  check((state='approved')=(approved_at is not null)),
  check(state='candidate' or decided_at is not null),
  check(suspended_at is null or state='approved')
);
-- Fil public : moments approuvés et non suspendus, du plus récent au plus ancien.
create index highlights_feed on bcr_app.highlights(approved_at desc,clip_id desc)
  where state='approved' and suspended_at is null;
create index highlights_by_match on bcr_app.highlights(event_id,match_day,match_ref,approved_at desc)
  where state='approved' and suspended_at is null;
create index highlights_review on bcr_app.highlights(state,created_at desc);

-- Joueurs concernés, dans l'ordre de la source : côté A puis B, position dans le côté.
create table bcr_app.highlight_players (
  clip_id uuid not null references bcr_app.highlights on delete cascade,
  id_bcr text not null references bcr_actif.registre,
  side text check(side in ('A','B')),
  position smallint not null check(position between 1 and 4),
  source text not null check(source in ('match','admin')),
  primary key(clip_id,id_bcr),
  unique(clip_id,position)
);
create index highlight_players_by_player on bcr_app.highlight_players(id_bcr,clip_id);

-- Un retrait par le titulaire ou l'administrateur interdit toute nouvelle attribution sur ce moment.
create table bcr_app.highlight_tag_blocks (
  clip_id uuid not null references bcr_app.highlights on delete cascade,
  id_bcr text not null references bcr_actif.registre,
  by_role text not null check(by_role in ('player','admin')),
  blocked_at timestamptz not null default clock_timestamp(),
  primary key(clip_id,id_bcr)
);

-- Trace des dépôts, attributions et décisions. Supprimée avec le moment, sans donnée de contact.
create table bcr_app.highlight_log (
  entry_id bigint generated always as identity primary key,
  clip_id uuid not null references bcr_app.highlights on delete cascade,
  actor_id uuid,
  actor_role text not null check(actor_role in ('system','admin','player')),
  action text not null check(action in ('submit','edit','approve','discard','suspend','restore','untag')),
  detail jsonb not null default '{}',
  at timestamptz not null default clock_timestamp(),
  check((actor_role='system')=(actor_id is null))
);
create index highlight_log_by_clip on bcr_app.highlight_log(clip_id,entry_id);

alter table bcr_app.highlights enable row level security;
alter table bcr_app.highlight_players enable row level security;
alter table bcr_app.highlight_tag_blocks enable row level security;
alter table bcr_app.highlight_log enable row level security;
revoke all on bcr_app.highlights,bcr_app.highlight_players,bcr_app.highlight_tag_blocks,bcr_app.highlight_log
  from public,anon,authenticated,service_role;

-- 3. Consentement à l'image. Il n'existe pas encore : aucun moment n'est diffusable.
-- L'étape 17 remplacera cette fonction (même signature) par la vérification du consentement de chaque
-- joueur attribué et de l'autorisation parentale d'un mineur. Tout le reste en dépend déjà.
create function bcr_app.highlight_consented(target uuid) returns boolean
language sql stable set search_path=pg_catalog as $$ select false $$;

-- Diffusable : approuvé, non suspendu, extrait prêt et consentement réuni.
create function bcr_app.highlight_visible(target uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
  select exists(select from bcr_app.highlights h join bcr_app.video_clips c using(clip_id)
    where h.clip_id=target and h.state='approved' and h.suspended_at is null and c.state='ready')
    and bcr_app.highlight_consented(target)
$$;

create function bcr_app.highlight_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('clip_unavailable','Extrait introuvable, refusé ou en suppression.','Clip not found, rejected or being deleted.'),
    ('highlight_unavailable','Moment fort introuvable.','Highlight not found.'),
    ('player_unavailable','Joueur introuvable ou retiré de ce moment fort.','Player not found or removed from this highlight.'),
    ('match_unavailable','Match introuvable ou non validé.','Match not found or not validated.'),
    ('match_mismatch','Chaque joueur doit avoir disputé ce match.','Every player must have played this match.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.video_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Légende facultative : une ligne de 280 caractères au plus, espaces réduits, sans balise ni contrôle.
-- Renvoie '' pour une légende refusée, null pour une légende absente.
create function bcr_app.highlight_caption(raw text) returns text
language sql immutable set search_path=pg_catalog as $$
  select case when raw is null or btrim(raw)='' then null
    when raw ~ '[[:cntrl:]<>]' or length(regexp_replace(btrim(raw),'\s+',' ','g'))>280 then ''
    else regexp_replace(btrim(raw),'\s+',' ','g') end
$$;

create function bcr_app.log_highlight(target uuid,actor uuid,role text,act text,info jsonb default '{}')
returns void language sql set search_path=pg_catalog as $$
  insert into bcr_app.highlight_log(clip_id,actor_id,actor_role,action,detail) values(target,actor,role,act,info)
$$;

-- Attribution automatique : les places validées de la rencontre, hors fiches retirées ou masquées.
create function bcr_app.highlight_auto_players(target uuid) returns integer
language plpgsql set search_path=pg_catalog as $$
declare h bcr_app.highlights; n integer;
begin
  select * into strict h from bcr_app.highlights where clip_id=target;
  delete from bcr_app.highlight_players where clip_id=target;
  if h.match_ref is null then return 0; end if;
  insert into bcr_app.highlight_players(clip_id,id_bcr,side,position,source)
    select target,s.player,s.side,row_number() over(order by s.side,s.position_in_side,s.player),'match'
    from bcr_stats.seats_v1 s join bcr_app.directory d on d.id_bcr=s.player
    where s.tournoi=h.event_id and s.jour=h.match_day and s.rencontre=h.match_ref
      and not exists(select from bcr_app.highlight_tag_blocks b where b.clip_id=target and b.id_bcr=s.player)
    order by s.side,s.position_in_side,s.player limit 4;
  get diagnostics n=row_count;
  return n;
end $$;

-- Lecture complète d'un moment, avec titre généré à partir du type et des noms courants.
create function bcr_app.highlight_card(target uuid) returns jsonb
language sql stable set search_path=pg_catalog as $$
  with h as (select * from bcr_app.highlights where clip_id=target),
  p as (select hp.id_bcr,hp.side,hp.position,d.nom from bcr_app.highlight_players hp
      join bcr_app.directory d using(id_bcr) where hp.clip_id=target),
  names as (select
      string_agg(nom,' / ' order by position) filter(where side='A') a,
      string_agg(nom,' / ' order by position) filter(where side='B') b,
      string_agg(nom,', ' order by position) filter(where side is null) other from p),
  label as (select bcr_app.highlight_kind(h.kind) k,e.title event_title,
      case when n.a is not null and n.b is not null then n.a||' – '||n.b
        else coalesce(nullif(concat_ws(', ',n.a,n.b,n.other),''),e.title) end who
    from h join bcr_app.events e using(event_id) cross join names n)
  select jsonb_build_object('clip_id',h.clip_id,
    'kind',(select k from label),
    'title',jsonb_build_object('fr',(select (k->>'fr')||' · '||who from label),
      'en',(select (k->>'en')||' · '||who from label)),
    'caption',h.caption,
    'duration_ms',(select c.end_ms-c.start_ms from bcr_app.video_clips c where c.clip_id=h.clip_id),
    'event',(select jsonb_build_object('id',e.event_id,'title',e.title,'starts_on',e.starts_on,'ends_on',e.ends_on)
      from bcr_app.events e where e.event_id=h.event_id),
    'day',h.match_day,'match',h.match_ref,
    'players',coalesce((select jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',nom,'side',side) order by position) from p),'[]'),
    'published_at',h.approved_at)
  from h
$$;

-- 4. Déposer un moment fort sur un extrait. Système : candidat. Administrateur : approuvé.
-- Un second dépôt sur le même extrait renvoie le moment existant sans le modifier.
create function public.bcr_highlight_submit_v1(p_clip uuid,p_kind text,p_caption text default null,
  p_confidence numeric default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare actor text:=bcr_app.video_actor(); account uuid:=bcr_app.session_user_id();
  c bcr_app.video_clips; r bcr_app.video_recordings; h bcr_app.highlights; clean_caption text; n integer;
begin
  if actor is null then return bcr_app.auth_error('role_denied'); end if;
  if actor='admin' and not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  clean_caption:=bcr_app.highlight_caption(p_caption);
  if p_clip is null or p_kind is null or bcr_app.highlight_kind(p_kind) is null or clean_caption=''
    or (p_confidence is not null and (actor='admin' or p_confidence not between 0 and 1))
    then return bcr_app.highlight_error('invalid_input'); end if;
  select * into c from bcr_app.video_clips where clip_id=p_clip for share;
  if not found or c.state not in ('queued','ready') then return bcr_app.highlight_error('clip_unavailable'); end if;
  select * into h from bcr_app.highlights where clip_id=p_clip;
  if found then
    return jsonb_build_object('ok',true,'clip_id',p_clip,'state',h.state,'duplicate',true);
  end if;
  select * into strict r from bcr_app.video_recordings where recording_id=c.recording_id;
  insert into bcr_app.highlights(clip_id,event_id,match_day,match_ref,kind,caption,origin,confidence,submitted_by,
      state,decided_at,decided_by,approved_at)
    values(p_clip,r.event_id,r.match_day,r.match_ref,p_kind,clean_caption,actor,round(p_confidence,3),
      case when actor='admin' then account end,
      case when actor='admin' then 'approved' else 'candidate' end,
      case when actor='admin' then clock_timestamp() end,
      case when actor='admin' then account end,
      case when actor='admin' then clock_timestamp() end)
    returning * into h;
  n:=bcr_app.highlight_auto_players(p_clip);
  perform bcr_app.log_highlight(p_clip,case when actor='admin' then account end,actor,'submit',
    jsonb_build_object('kind',p_kind,'players',n));
  raise log '%',jsonb_build_object('event','bcr.highlight.submitted','origin',actor,'players',n);
  return jsonb_build_object('ok',true,'clip_id',p_clip,'state',h.state,'duplicate',false,'players',n);
end $$;

-- 5. Correction par l'administrateur. État complet : type, légende, rencontre, joueurs.
-- p_players null : attribution automatique depuis la rencontre. Une liste : attribution manuelle.
-- La rencontre doit être validée, sauf celle déclarée avec l'enregistrement (résultat pas encore publié).
create function public.bcr_admin_highlight_edit_v1(p_clip uuid,p_kind text,p_caption text default null,
  p_day date default null,p_match text default null,p_players text[] default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); h bcr_app.highlights; r bcr_app.video_recordings;
  clean_caption text; before_value jsonb; after_value jsonb; own_match boolean;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  clean_caption:=bcr_app.highlight_caption(p_caption);
  if p_clip is null or p_kind is null or bcr_app.highlight_kind(p_kind) is null or clean_caption=''
    or (p_day is null)<>(p_match is null)
    or (p_match is not null and (length(p_match) not between 1 and 200 or p_match~'[[:cntrl:]]'))
    or (p_players is not null and (cardinality(p_players)>4 or array_position(p_players,null) is not null
      or (select count(distinct x) from unnest(p_players) x)<>cardinality(p_players)))
    then return bcr_app.highlight_error('invalid_input'); end if;
  select * into h from bcr_app.highlights where clip_id=p_clip for update;
  if not found then return bcr_app.highlight_error('highlight_unavailable'); end if;
  select * into strict r from bcr_app.video_recordings where recording_id=
    (select recording_id from bcr_app.video_clips where clip_id=p_clip);
  own_match:=(p_day,p_match) is not distinct from (r.match_day,r.match_ref);
  if p_match is not null and not own_match and not exists(select from bcr_stats.seats_v1
      where tournoi=h.event_id and jour=p_day and rencontre=p_match)
    then return bcr_app.highlight_error('match_unavailable'); end if;
  if p_players is not null and exists(select from unnest(p_players) x
      where not exists(select from bcr_app.directory where id_bcr=x)
        or exists(select from bcr_app.highlight_tag_blocks b where b.clip_id=p_clip and b.id_bcr=x))
    then return bcr_app.highlight_error('player_unavailable'); end if;
  if p_players is not null and p_match is not null and exists(select from unnest(p_players) x
      where not exists(select from bcr_stats.seats_v1 s
        where s.tournoi=h.event_id and s.jour=p_day and s.rencontre=p_match and s.player=x))
    then return bcr_app.highlight_error('match_mismatch'); end if;
  before_value:=bcr_app.highlight_card(p_clip);
  update bcr_app.highlights set kind=p_kind,caption=clean_caption,match_day=p_day,match_ref=p_match where clip_id=p_clip;
  if p_players is null then
    perform bcr_app.highlight_auto_players(p_clip);
  else
    delete from bcr_app.highlight_players where clip_id=p_clip;
    insert into bcr_app.highlight_players(clip_id,id_bcr,side,position,source)
      select p_clip,x,s.side,n,'admin' from unnest(p_players) with ordinality u(x,n)
      left join bcr_stats.seats_v1 s on p_match is not null and s.tournoi=h.event_id and s.jour=p_day
        and s.rencontre=p_match and s.player=x;
  end if;
  after_value:=bcr_app.highlight_card(p_clip);
  if after_value-'published_at' is distinct from before_value-'published_at' then
    perform bcr_app.log_highlight(p_clip,account,'admin','edit',jsonb_build_object('kind',p_kind,
      'day',p_day,'match',p_match,'players',coalesce(to_jsonb(p_players),'"auto"'::jsonb)));
  end if;
  return jsonb_build_object('ok',true,'state',h.state,'visible',bcr_app.highlight_visible(p_clip))||after_value;
end $$;

-- 6. Décision de l'administrateur : approuver, écarter, suspendre, rétablir.
create function public.bcr_admin_highlight_review_v1(p_clip uuid,p_action text,p_note text default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); h bcr_app.highlights; note text:=bcr_app.clean_note(p_note);
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_clip is null or p_action is null or p_action not in ('approve','discard','suspend','restore')
    or (p_note is not null and note is null and btrim(p_note)<>'')
    then return bcr_app.highlight_error('invalid_input'); end if;
  select * into h from bcr_app.highlights where clip_id=p_clip for update;
  if not found then return bcr_app.highlight_error('highlight_unavailable'); end if;
  if (p_action in ('suspend','restore') and h.state<>'approved')
    or (p_action='approve' and h.state='approved') or (p_action='discard' and h.state='discarded')
    then return bcr_app.highlight_error('invalid_input'); end if;
  if p_action='approve' and not exists(select from bcr_app.video_clips where clip_id=p_clip and state in ('queued','ready'))
    then return bcr_app.highlight_error('clip_unavailable'); end if;
  update bcr_app.highlights set
    state=case p_action when 'approve' then 'approved' when 'discard' then 'discarded' else state end,
    decided_at=case when p_action in ('approve','discard') then clock_timestamp() else decided_at end,
    decided_by=case when p_action in ('approve','discard') then account else decided_by end,
    approved_at=case p_action when 'approve' then clock_timestamp() when 'discard' then null else approved_at end,
    suspended_at=case p_action when 'suspend' then clock_timestamp() when 'restore' then null
      when 'discard' then null else suspended_at end
    where clip_id=p_clip returning * into h;
  perform bcr_app.log_highlight(p_clip,account,'admin',p_action,
    case when note is not null then jsonb_build_object('note',note) else '{}' end);
  raise log '%',jsonb_build_object('event','bcr.highlight.review','action',p_action);
  return jsonb_build_object('ok',true,'clip_id',p_clip,'state',h.state,'suspended',h.suspended_at is not null,
    'visible',bcr_app.highlight_visible(p_clip));
end $$;

-- 7. Le titulaire de la fiche ou l'administrateur retire un nom. Aucune réattribution possible ensuite.
create function public.bcr_highlight_untag_v1(p_clip uuid,p_player text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); role text;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.media_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if p_clip is null or p_player is null then return bcr_app.highlight_error('invalid_input'); end if;
  if bcr_app.athlete() is not null and bcr_app.profile_owner(p_player)=account then role:='player';
  elsif bcr_app.usage_admin() then role:='admin';
  else return bcr_app.auth_error('role_denied'); end if;
  perform from bcr_app.highlights where clip_id=p_clip for update;
  if not found then return bcr_app.auth_error('role_denied'); end if;
  if exists(select from bcr_app.highlight_tag_blocks where clip_id=p_clip and id_bcr=p_player) then
    return jsonb_build_object('ok',true,'clip_id',p_clip,'removed',true);
  end if;
  if not exists(select from bcr_app.highlight_players where clip_id=p_clip and id_bcr=p_player)
    then return bcr_app.auth_error('role_denied'); end if;
  delete from bcr_app.highlight_players where clip_id=p_clip and id_bcr=p_player;
  insert into bcr_app.highlight_tag_blocks(clip_id,id_bcr,by_role) values(p_clip,p_player,role);
  perform bcr_app.log_highlight(p_clip,account,role,'untag',jsonb_build_object('player',p_player));
  raise log '%',jsonb_build_object('event','bcr.highlight.untagged','by',role);
  return jsonb_build_object('ok',true,'clip_id',p_clip,'removed',true);
end $$;

-- 8. File de l'administrateur : candidats, approuvés, écartés, suspendus ou tous.
create function public.bcr_admin_highlights_v1(p_state text default 'candidate',p_limit integer default 20,
  p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if not bcr_app.media_rate(bcr_app.session_user_id()) then return bcr_app.auth_error('rate_limited'); end if;
  if p_state is null or p_state not in ('candidate','approved','discarded','suspended','all')
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.highlight_error('invalid_input'); end if;
  select coalesce(jsonb_agg(bcr_app.highlight_card(x.clip_id)||jsonb_build_object(
      'state',x.state,'suspended',x.suspended_at is not null,'origin',x.origin,'confidence',x.confidence,
      'created_at',x.created_at,'decided_at',x.decided_at,'clip_state',x.clip_state,
      'visible',bcr_app.highlight_visible(x.clip_id),
      'waiting',case when x.state<>'approved' or x.suspended_at is not null then null
        when x.clip_state<>'ready' then 'clip' when not bcr_app.highlight_consented(x.clip_id) then 'consent' end,
      'removed_players',(select coalesce(jsonb_agg(b.id_bcr order by b.id_bcr),'[]')
        from bcr_app.highlight_tag_blocks b where b.clip_id=x.clip_id))
    order by x.created_at desc,x.clip_id),'[]') into result
  from (select h.*,c.state clip_state from bcr_app.highlights h join bcr_app.video_clips c using(clip_id)
    where c.state<>'deleting' and case p_state when 'all' then true
      when 'suspended' then h.suspended_at is not null
      when 'approved' then h.state='approved' and h.suspended_at is null
      else h.state=p_state end
    order by h.created_at desc,h.clip_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- 9. Lectures publiques (invités et sessions). Vides tant que le consentement n'existe pas.
-- Sans filtre : fil de l'accueil. p_player : fiche joueur. p_event (+ p_day + p_match) : tournoi ou match.
-- Pagination par curseur (p_before, p_before_id) pour faire défiler sans doublon.
create function public.bcr_highlights_v1(p_player text default null,p_event uuid default null,
  p_day date default null,p_match text default null,p_limit integer default 4,
  p_before timestamptz default null,p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare page jsonb;
begin
  if p_limit is null or p_limit not between 1 and 20 or (p_before is null)<>(p_before_id is null)
    or (p_player is not null and p_event is not null) or (p_day is not null and p_event is null)
    or (p_match is not null and p_day is null)
    or (p_player is not null and length(p_player)>60) or (p_match is not null and length(p_match)>200)
    then return bcr_app.highlight_error('invalid_input'); end if;
  if p_player is not null and not exists(select from bcr_app.directory where id_bcr=p_player)
    then return bcr_app.highlight_error('player_unavailable'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',x.clip_id,'at',x.approved_at) order by x.approved_at desc,x.clip_id desc),'[]')
    into page from (
    select h.clip_id,h.approved_at from bcr_app.highlights h
    where h.state='approved' and h.suspended_at is null
      and (p_player is null or exists(select from bcr_app.highlight_players hp where hp.clip_id=h.clip_id and hp.id_bcr=p_player))
      and (p_event is null or h.event_id=p_event)
      and (p_day is null or h.match_day=p_day)
      and (p_match is null or h.match_ref=p_match)
      and (p_before is null or (h.approved_at,h.clip_id)<(p_before,p_before_id))
      and bcr_app.highlight_visible(h.clip_id)
    order by h.approved_at desc,h.clip_id desc limit p_limit+1) x;
  return jsonb_build_object('ok',true,
    'items',(select coalesce(jsonb_agg(bcr_app.highlight_card((e->>'id')::uuid) order by i),'[]')
      from jsonb_array_elements(page) with ordinality t(e,i) where i<=p_limit),
    'next',case when jsonb_array_length(page)>p_limit then jsonb_build_object(
      'before',page->(p_limit-1)->'at','before_id',page->(p_limit-1)->'id') end);
end $$;

create function public.bcr_highlight_v1(p_clip uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_clip is null then return bcr_app.highlight_error('invalid_input'); end if;
  if not bcr_app.highlight_visible(p_clip) then return bcr_app.highlight_error('highlight_unavailable'); end if;
  return jsonb_build_object('ok',true)||bcr_app.highlight_card(p_clip);
end $$;

-- Lien vidéo ou aperçu d'un moment diffusable. Le service média signe le chemin renvoyé.
create function public.bcr_highlight_access_v1(p_clip uuid,p_part text default 'clip') returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
begin
  if p_clip is null or p_part is null or p_part not in ('clip','poster') then return bcr_app.highlight_error('invalid_input'); end if;
  if not bcr_app.highlight_visible(p_clip) then return bcr_app.highlight_error('highlight_unavailable'); end if;
  return jsonb_build_object('ok',true,'bucket','bcr-clips',
    'path',case when p_part='clip' then bcr_app.clip_key(p_clip) else bcr_app.poster_key(p_clip) end,
    'ttl',(select signed_seconds from bcr_app.video_limits where singleton));
end $$;

revoke all on function bcr_app.highlight_kind(text),bcr_app.highlight_consented(uuid),bcr_app.highlight_visible(uuid),
  bcr_app.highlight_error(text),bcr_app.highlight_caption(text),bcr_app.log_highlight(uuid,uuid,text,text,jsonb),
  bcr_app.highlight_auto_players(uuid),bcr_app.highlight_card(uuid),
  public.bcr_highlight_submit_v1(uuid,text,text,numeric),
  public.bcr_admin_highlight_edit_v1(uuid,text,text,date,text,text[]),
  public.bcr_admin_highlight_review_v1(uuid,text,text),
  public.bcr_highlight_untag_v1(uuid,text),
  public.bcr_admin_highlights_v1(text,integer,integer),
  public.bcr_highlights_v1(text,uuid,date,text,integer,timestamptz,uuid),
  public.bcr_highlight_v1(uuid),
  public.bcr_highlight_access_v1(uuid,text) from public,anon,authenticated,service_role;
-- Dépôt : administrateur (session) ou système (clé de service, future IA).
grant execute on function public.bcr_highlight_submit_v1(uuid,text,text,numeric) to authenticated,service_role;
grant execute on function public.bcr_admin_highlight_edit_v1(uuid,text,text,date,text,text[]),
  public.bcr_admin_highlight_review_v1(uuid,text,text),
  public.bcr_highlight_untag_v1(uuid,text),
  public.bcr_admin_highlights_v1(text,integer,integer) to authenticated;
grant execute on function public.bcr_highlights_v1(text,uuid,date,text,integer,timestamptz,uuid),
  public.bcr_highlight_v1(uuid),
  public.bcr_highlight_access_v1(uuid,text) to anon,authenticated;
