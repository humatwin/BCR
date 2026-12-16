-- 23 • Joueurs favoris et carte de partage (étape 15/20). Une transaction après 21.
-- Décisions du propriétaire (2026-12-16) : pas de fil d'actualité, de J'aime ni de commentaires.
--  1. Tout compte BCR (athlète, parent, entraîneur, photographe) peut mettre une fiche joueur en favori.
--     Un favori ne donne aucun droit sur la fiche ; la tutelle garde sa propre preuve (étape 1).
--  2. Les favoris s'affichent dans « Trouve un joueur » pour ouvrir la fiche plus vite.
--  3. Tournois : les siens d'abord, puis ceux où jouent ses favoris, puis les autres. La priorité ne vaut que
--     pour un tournoi en cours ou terminé depuis moins de 14 jours (heure de Montréal) ; les plus anciens restent
--     à leur date avec la mention des favoris. Sans collecte des inscriptions, un tournoi n'est reconnu qu'à partir
--     d'un match publié du joueur.
--  4. Partage Instagram : l'app dessine l'image ; le serveur fournit une carte publique en un seul appel.
-- Corrige le contrôle des favoris de l'étape 1, qui exigeait un réglage public explicite alors que l'étape 5 a
-- rendu le répertoire public par défaut : il suit désormais bcr_app.directory (suspension explicite prioritaire).
-- Aucune table de l'étape 1 n'est modifiée. Aucun cron, fournisseur ni coût.
do $$ begin
  if to_regclass('bcr_app.notifications') is null or to_regclass('bcr_app.directory') is null
  then raise exception 'Les migrations 10 et 21 doivent être installées avant 23' using errcode='55000'; end if;
  if to_regclass('bcr_app.favorite_requests') is not null
  then raise exception '23 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Règle de suivi alignée sur le répertoire public. Même signature : le déclencheur et la vue de 06 la reprennent.
create or replace function bcr_app.can_follow(account_id uuid,player_id text) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(select from bcr_app.directory where id_bcr=player_id)
 or exists(select from bcr_app.guardians where user_id=account_id and id_bcr=player_id)
$$;

-- 2. Limite de débit par compte (écritures seulement).
create table bcr_app.favorite_requests (
  user_id uuid primary key references bcr_app.users on delete cascade,
  since timestamptz not null,
  calls integer not null
);
alter table bcr_app.favorite_requests enable row level security;
revoke all on bcr_app.favorite_requests from public,anon,authenticated,service_role;

create function bcr_app.favorite_limit() returns integer
language sql immutable set search_path=pg_catalog as $$ select 500 $$;

create function bcr_app.favorite_rate(account uuid) returns boolean
language plpgsql set search_path=pg_catalog as $$
declare cutoff timestamptz:=clock_timestamp()-interval '1 minute';
begin
  insert into bcr_app.favorite_requests as r values(account,clock_timestamp(),1)
  on conflict(user_id) do update set
    since=case when r.since<=cutoff then excluded.since else r.since end,
    calls=case when r.since<=cutoff then 1 else r.calls+1 end
  where r.since<=cutoff or r.calls<60;
  return found;
end $$;

create function bcr_app.favorite_error(k text) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare f text; e text;
begin
  select t.fr,t.en into f,e from (values
    ('unavailable','Cette fiche est indisponible.','This profile is unavailable.'),
    ('own_profile','C''est ta propre fiche.','This is your own profile.'),
    ('favorites_full','Tu as atteint 500 favoris. Retires-en un pour en ajouter un autre.',
      'You reached 500 favourites. Remove one to add another.')
  ) t(code,fr,en) where t.code=k;
  if not found then return bcr_app.auth_error(k); end if;
  return jsonb_build_object('ok',false,'code',k,'message',jsonb_build_object('fr',f,'en',e));
end $$;

-- Compte inscrit et non suspendu (la session vérifie déjà la suspension).
create function bcr_app.favorite_account(account uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
  select exists(select from bcr_app.account_settings a join bcr_app.users u using(user_id)
    where a.user_id=account and a.blocked_at is null)
$$;

-- Photo de profil publiée d'un titulaire majeur et non suspendu, comme bcr_profile_v1 pour un tiers.
create function bcr_app.profile_avatar(target text) returns uuid
language sql stable set search_path=pg_catalog as $$
  select m.media_id from bcr_app.profile_details d
    join bcr_app.account_settings a on a.user_id=d.author_id and a.age_band='adult' and a.blocked_at is null
    join bcr_app.media m on m.media_id=(d.fields->>'avatar')::uuid and m.author_id=d.author_id
    join bcr_app.media_files f on f.media_id=m.media_id and f.use_case='avatar' and f.state='ready'
      and f.published_at<=statement_timestamp()
  where d.id_bcr=target and d.author_id in (select bcr_app.profile_owner(target))
    and d.fields->>'avatar' ~ '^[0-9a-f-]{36}$'
  limit 1
$$;

-- Fiches détenues par le compte : officielle (lien en vigueur) et amateur.
create function bcr_app.my_profiles(account uuid) returns text[]
language sql stable set search_path=pg_catalog as $$
  select coalesce(array_agg(id_bcr),'{}') from (
    select id_bcr from bcr_app.current_links where user_id=account
    union select id_bcr from bcr_app.amateur_profiles where user_id=account) x
$$;

-- Favoris visibles du compte (une fiche suspendue disparaît sans perdre le favori).
create function bcr_app.my_favorites(account uuid) returns text[]
language sql stable set search_path=pg_catalog as $$
  select coalesce(array_agg(f.id_bcr),'{}') from bcr_app.favorites f
  where f.user_id=account and bcr_app.can_follow(account,f.id_bcr)
$$;

-- 3. Ajouter ou retirer un favori. Répéter la même demande ne change rien.
create function public.bcr_favorite_set_v1(p_player text,p_favorite boolean default true) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); n integer;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.favorite_account(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if p_player is null or length(p_player) not between 1 and 60 or p_favorite is null
    then return bcr_app.favorite_error('invalid_input'); end if;
  if not bcr_app.favorite_rate(account) then return bcr_app.auth_error('rate_limited'); end if;
  if not p_favorite then
    delete from bcr_app.favorites where user_id=account and id_bcr=p_player;
  elsif not exists(select from bcr_app.favorites where user_id=account and id_bcr=p_player) then
    if not bcr_app.can_follow(account,p_player) then return bcr_app.favorite_error('unavailable'); end if;
    if p_player=any(bcr_app.my_profiles(account)) then return bcr_app.favorite_error('own_profile'); end if;
    -- Verrou du compte : deux ajouts simultanés ne dépassent pas le plafond.
    perform from bcr_app.users where user_id=account for update;
    select count(*) into n from bcr_app.favorites where user_id=account;
    if n>=bcr_app.favorite_limit() then return bcr_app.favorite_error('favorites_full'); end if;
    insert into bcr_app.favorites(user_id,id_bcr) values(account,p_player) on conflict do nothing;
  end if;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'favorite',p_favorite,
    'count',(select count(*) from bcr_app.favorites where user_id=account),'limit',bcr_app.favorite_limit());
end $$;

-- 4. Liste pour « Trouve un joueur », par ordre alphabétique.
create function public.bcr_favorites_v1(p_limit integer default 50,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); result jsonb; n integer;
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.favorite_account(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 500
    then return bcr_app.favorite_error('invalid_input'); end if;
  select count(*) into n from bcr_app.favorites f join bcr_app.directory d using(id_bcr) where f.user_id=account;
  select coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',nom,
      'kind',case when cle_interne like 'amateur|%' then 'amateur' else 'competition' end,
      'avatar',bcr_app.profile_avatar(id_bcr),'since',created_at) order by lower(nom),id_bcr),'[]') into result
    from (select d.id_bcr,d.nom,d.cle_interne,f.created_at from bcr_app.favorites f join bcr_app.directory d using(id_bcr)
      where f.user_id=account order by lower(d.nom),d.id_bcr limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'total',n,'limit',bcr_app.favorite_limit(),'items',result);
end $$;

-- 5. État de l'étoile pour une fiche ou une page de résultats (50 fiches au plus).
create function public.bcr_favorite_state_v1(p_players text[]) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id();
begin
  if account is null then return bcr_app.auth_error('session_required'); end if;
  if not bcr_app.favorite_account(account) then return bcr_app.auth_error('onboarding_required'); end if;
  if p_players is null or cardinality(p_players) not between 1 and 50
    or exists(select from unnest(p_players) p where p is null or length(p)>60)
    then return bcr_app.favorite_error('invalid_input'); end if;
  return jsonb_build_object('ok',true,'favorites',(select coalesce(jsonb_agg(f.id_bcr order by f.id_bcr),'[]')
    from bcr_app.favorites f where f.user_id=account and f.id_bcr=any(p_players)
      and bcr_app.can_follow(account,f.id_bcr)));
end $$;

-- 6. Tournois avec priorité : les siens, puis ceux des favoris. Même recherche et mêmes bornes que v1.
-- Un invité reçoit l'ordre de v1 (relation nulle).
create function public.bcr_find_events_v2(p_query text default null,p_limit integer default 20,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id(); q text:=lower(btrim(p_query)); result jsonb;
  today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  mine text[]:='{}'; favs text[]:='{}'; hot_mine uuid[]:='{}'; hot_fav uuid[]:='{}';
begin
  if (p_query is not null and (length(q) not between 2 and 100 or p_query~'[[:cntrl:]]'))
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.favorite_error('invalid_input'); end if;
  if account is not null and bcr_app.favorite_account(account) then
    mine:=bcr_app.my_profiles(account);
    favs:=bcr_app.my_favorites(account);
    -- Matchs publiés des 45 derniers jours (index activite_bcr), puis fenêtre de 14 jours sur la fin du tournoi.
    select coalesce(array_agg(distinct tournoi) filter (where id_bcr=any(mine)),'{}'),
           coalesce(array_agg(distinct tournoi) filter (where id_bcr=any(favs)),'{}')
      into hot_mine,hot_fav
      from bcr_actif.participations where id_bcr=any(mine||favs) and jour>=today-45;
  end if;
  with t as (
    select distinct on(tid) tid id,btrim(title) title,starts_on,ends_on from bcr_sync.tournaments order by tid,batch desc
  ), ranked as (
    select t.*,
      case when coalesce(t.ends_on,t.starts_on)>=today-14 and t.id=any(hot_mine) then 0
           when coalesce(t.ends_on,t.starts_on)>=today-14 and t.id=any(hot_fav) then 1 else 2 end prio
    from t where q is null or strpos(lower(t.title),q)>0
  ), page as (
    select * from ranked order by prio,starts_on desc nulls last,id limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'starts_on',p.starts_on,'ends_on',p.ends_on,
      'relation',case p.prio when 0 then 'mine' when 1 then 'favorite' end,
      'favorites',coalesce(fv.items,'[]'),'favorites_count',coalesce(fv.n,0))
      order by p.prio,p.starts_on desc nulls last,p.id),'[]') into result
  from page p
  left join lateral (
    select count(*) n,jsonb_agg(jsonb_build_object('id_bcr',x.id_bcr,'name',x.nom) order by lower(x.nom),x.id_bcr)
      filter (where x.k<=5) items
    from (select d.id_bcr,d.nom,row_number() over(order by lower(d.nom),d.id_bcr) k
      from (select distinct id_bcr from bcr_actif.participations where tournoi=p.id and id_bcr=any(favs)) pp
      join bcr_app.directory d using(id_bcr)) x
  ) fv on cardinality(favs)>0;
  return jsonb_build_object('ok',true,'items',result,'priority_days',14);
end $$;

-- 7. Carte de partage d'une fiche (Instagram). Publique, sans numéro de membre ni champ privé.
-- Reprend bcr_profile_v1 et bcr_ranking_position_v1 pour suivre leurs règles (mineurs, suspensions, divisions).
create function public.bcr_profile_card_v1(p_player text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare prof jsonb; pos jsonb; info jsonb; since date:=(statement_timestamp() at time zone 'America/Toronto')::date-365;
  season jsonb; ratings jsonb;
begin
  if p_player is null or length(p_player) not between 1 and 60 then return bcr_app.favorite_error('invalid_input'); end if;
  prof:=public.bcr_profile_v1(p_player);
  if (prof->>'ok')::boolean is not true then return bcr_app.favorite_error('unavailable'); end if;
  pos:=public.bcr_ranking_position_v1(p_player);
  info:=coalesce(prof->'fields','{}');
  select coalesce(jsonb_agg(r||jsonb_build_object('provisional',coalesce(v.provisional,(r->>'matches')::int<15))
      order by r->>'pool'),'[]') into ratings
    from jsonb_array_elements(coalesce(prof->'ratings','[]')) r
    left join bcr_app.ratings v on v.id_bcr=p_player and v.pool=r->>'pool' and v.version=r->>'version';
  select jsonb_build_object('since',since,'matches',count(*),'wins',count(*) filter (where won),
      'losses',count(*) filter (where not won)) into season
    from bcr_stats.seats_v1 where player=p_player and jour>=since;
  return jsonb_build_object('ok',true,'id_bcr',p_player,'name',prof->>'name','kind',prof->>'kind',
    'avatar',info->'avatar','cover',info->'cover','club',info->'club','city',info->'city','province',info->'province',
    'instagram',info->'instagram','ratings',ratings,
    'rankings',coalesce((select jsonb_agg(x order by x->>'board') from jsonb_array_elements(coalesce(pos->'positions','[]')) x
      where x->>'scope'='canada' and x->>'age' is null),'[]'),
    'national',coalesce(pos->'national','[]'),'season',season,'snapshot',pos->'snapshot');
end $$;

revoke all on function bcr_app.favorite_limit(),bcr_app.favorite_rate(uuid),bcr_app.favorite_error(text),
  bcr_app.favorite_account(uuid),bcr_app.profile_avatar(text),bcr_app.my_profiles(uuid),bcr_app.my_favorites(uuid),
  public.bcr_favorite_set_v1(text,boolean),public.bcr_favorites_v1(integer,integer),
  public.bcr_favorite_state_v1(text[]),public.bcr_find_events_v2(text,integer,integer),
  public.bcr_profile_card_v1(text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_favorite_set_v1(text,boolean),public.bcr_favorites_v1(integer,integer),
  public.bcr_favorite_state_v1(text[]) to authenticated;
grant execute on function public.bcr_find_events_v2(text,integer,integer),public.bcr_profile_card_v1(text)
  to anon,authenticated;
