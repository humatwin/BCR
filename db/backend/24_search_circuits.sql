-- Migration 24 : recherche de joueurs mise en avant et tournois par circuit (demande de JN, 2026-12-16).
-- Lecture seule, aucune table nouvelle. Dépend de la migration 23 de l'étape 15 (favoris :
-- bcr_app.my_profiles, my_favorites, favorite_account, favorite_error), déjà installée sur staging.
--
-- 1. bcr_find_profiles_v1 (remplacée, même signature) : à recherche égale, les joueurs les mieux cotés
--    et les plus actifs passent en premier. Un nom identique à la recherche reste en tête. Trois champs
--    s'ajoutent à chaque ligne : best_rating, best_pool et tournaments (tournois des 365 derniers jours).
-- 2. bcr_app.event_circuit : classe un tournoi du calendrier en abc, rseq_university, canada ou null.
-- 3. bcr_find_events_v3 : v2 de l'étape 15 avec p_scope (main : ABC, RSEQ universitaire, canadiens ;
--    other : tous les autres ; all) et le champ circuit.

-- Indice de mise en avant d'un joueur : sa meilleure cote prudente (cote moins incertitude, sur ses trois
-- disciplines), plus 10 points par tournoi joué dans les 365 derniers jours, jusqu'à 10 tournois.
-- La cote prudente favorise déjà un joueur qui joue beaucoup : son incertitude baisse à chaque match.
-- Sans cote, l'indice est nul et le joueur passe après ceux qui en ont une.
create or replace function bcr_app.player_prominence(p_player text, p_since date)
returns table(score double precision, best_rating double precision, best_pool text, tournaments int)
language sql stable set search_path=pg_catalog as $$
  select r.prudent+10*least(t.n,10), r.rating, r.pool, t.n
  from (select count(distinct tournoi)::int n from bcr_actif.participations
          where id_bcr=p_player and jour>=p_since) t
  left join lateral (select rating-rd prudent,rating,pool from bcr_app.ratings
          where id_bcr=p_player order by rating-rd desc,pool limit 1) r on true
$$;

create or replace function public.bcr_find_profiles_v1(p_query text,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb; words text[]; joined text;
  since date:=(statement_timestamp() at time zone 'America/Toronto')::date-365;
begin
  if p_query is null or length(btrim(p_query)) not between 2 and 100 or p_query~'[[:cntrl:]]'
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.profile_error('invalid_input'); end if;
  -- Chaque mot cherché doit commencer un mot du nom, dans n'importe quel ordre, accents, majuscules et traits
  -- d'union ignorés (correctif bcr_profiles_v1_search_words). Ordre (migration 24) : nom identique à la
  -- recherche, puis indice de mise en avant (cote prudente et tournois de l'année), puis les noms qui
  -- commencent par la recherche, puis l'ordre alphabétique.
  words:=array(select w from regexp_split_to_table(bcr_sync.norm(p_query),' ') w where w<>'' limit 6);
  if cardinality(words)=0 then return bcr_app.profile_error('invalid_input'); end if;
  joined:=array_to_string(words,' ');
  with hits as (
    select id_bcr,nom as name,case when cle_interne like 'amateur|%' then 'amateur' else 'competition' end as kind,
      bcr_sync.norm(nom)=joined exact,starts_with(bcr_sync.norm(nom),joined) first
    from bcr_app.directory d
    where not exists(select from unnest(words) w where position(' '||w in ' '||bcr_sync.norm(d.nom))=0)
  ), ranked as (
    select h.*,p.score,p.best_rating,p.best_pool,p.tournaments
    from hits h cross join lateral bcr_app.player_prominence(h.id_bcr,since) p
    order by h.exact desc,p.score desc nulls last,h.first desc,lower(h.name),h.id_bcr
    limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',name,'kind',kind,
      'best_rating',round(best_rating::numeric,1),'best_pool',best_pool,'tournaments',tournaments)
    order by exact desc,score desc nulls last,first desc,lower(name),id_bcr),'[]') into result
  from ranked;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- Circuit d'un tournoi d'après son titre et son organisateur (calendrier de tournamentsoftware).
--  abc             : circuit ABC de Badminton Québec (« ABC 3 - Sainte-Thérèse 2026 - Yonex »).
--  rseq_university : RSEQ universitaire (organisateur « RSEQ » seul, ou RSEQ et « universitaire »).
--                    Le RSEQ collégial et le scolaire régional restent dans « autres ».
--  canada          : tournois de Badminton Canada (Opens, Junior Elite, Super Series, championnats
--                    canadiens), Canadian International Challenge et nationaux de l'ACSC (CCAA).
--                    Les séries provinciales publiées sous Badminton Canada (AJC, Ontario Junior),
--                    le scolaire et les inscriptions canadiennes à l'étranger restent dans « autres ».
create or replace function bcr_app.event_circuit(p_title text,p_organizer text) returns text
language sql immutable parallel safe set search_path=pg_catalog as $$
  select case
    when p_organizer ~* '^\s*badminton qu[eé]bec\s*$' and p_title ~* '^\s*ABC\M' then 'abc'
    when p_organizer ~* '^\s*RSEQ\s*$'
      or (coalesce(p_organizer,'')||' '||coalesce(p_title,'')) ~* 'RSEQ' and p_title ~* 'universit' then 'rseq_university'
    when p_organizer ~* '^\s*badminton canada\s*$'
      and p_title !~* '(\mAJC\M|ontario junior|scolaire|CAN entries)' then 'canada'
    when p_organizer ~* '^\s*badminton canada international\s*$' and p_title ~* '\mcanadian\M' then 'canada'
    when p_organizer ~* '^\s*canadian collegiate athletic association\s*$' then 'canada'
  end
$$;

create or replace function public.bcr_find_events_v3(p_query text default null,p_scope text default 'main',
  p_limit integer default 20,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  account uuid:=bcr_app.session_user_id(); q text:=lower(btrim(p_query)); result jsonb;
  today date:=(statement_timestamp() at time zone 'America/Toronto')::date;
  mine text[]:='{}'; favs text[]:='{}'; hot_mine uuid[]:='{}'; hot_fav uuid[]:='{}';
begin
  if (p_query is not null and (length(q) not between 2 and 100 or p_query~'[[:cntrl:]]'))
    or p_scope is null or p_scope not in ('main','other','all')
    or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.favorite_error('invalid_input'); end if;
  if account is not null and bcr_app.favorite_account(account) then
    mine:=bcr_app.my_profiles(account);
    favs:=bcr_app.my_favorites(account);
    select coalesce(array_agg(distinct tournoi) filter (where id_bcr=any(mine)),'{}'),
           coalesce(array_agg(distinct tournoi) filter (where id_bcr=any(favs)),'{}')
      into hot_mine,hot_fav
      from bcr_actif.participations where id_bcr=any(mine||favs) and jour>=today-45;
  end if;
  with t as (
    select distinct on(tid) tid id,btrim(title) title,starts_on,ends_on,bcr_app.event_circuit(title,organizer) circuit
    from bcr_sync.tournaments order by tid,batch desc
  ), ranked as (
    select t.*,
      case when coalesce(t.ends_on,t.starts_on)>=today-14 and t.id=any(hot_mine) then 0
           when coalesce(t.ends_on,t.starts_on)>=today-14 and t.id=any(hot_fav) then 1 else 2 end prio
    from t where (q is null or strpos(lower(t.title),q)>0)
      and (p_scope='all' or (p_scope='main')=(t.circuit is not null))
  ), page as (
    select * from ranked order by prio,starts_on desc nulls last,id limit p_limit offset p_offset
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'starts_on',p.starts_on,'ends_on',p.ends_on,
      'circuit',p.circuit,'relation',case p.prio when 0 then 'mine' when 1 then 'favorite' end,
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
  return jsonb_build_object('ok',true,'items',result,'scope',p_scope,'priority_days',14);
end $$;

revoke all on function bcr_app.player_prominence(text,date),bcr_app.event_circuit(text,text),
  public.bcr_find_events_v3(text,text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.bcr_find_events_v3(text,text,integer,integer) to anon,authenticated;
