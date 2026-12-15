-- 16 • Cote BCR Glicko-2 v2 (étape 10). Une transaction après 15.
-- La v1 reste calculée à l'identique pour comparaison et pour bcr_ratings_v1. La v2 devient la cote publiée :
-- trois cotes indépendantes (simple, double, mixte), force d'une paire = moyenne des deux partenaires,
-- statut provisoire sous 15 matchs par cote, et seuls les tournois reconnus (Badminton Canada,
-- Badminton Québec / ABC, RSEQ) comptent. Aucune donnée de collecte n'est modifiée.
do $$ begin
  if to_regclass('bcr_app.claim_failures') is null
  then raise exception 'La migration 15 doit être installée avant 16' using errcode='55000'; end if;
  if to_regclass('bcr_stats.ratings_v2') is not null
  then raise exception '16 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Tournois reconnus. Décision de l'administrateur, prioritaire sur la règle automatique.
create table bcr_app.rating_events (
  event_id uuid primary key,
  included boolean not null,
  body text check(body in ('canada','quebec','rseq')),
  note text check(note is null or length(note) between 1 and 500),
  decided_by uuid not null references bcr_app.users,
  decided_at timestamptz not null default clock_timestamp(),
  check(not included or body is not null)
);
alter table bcr_app.rating_events enable row level security;
revoke all on bcr_app.rating_events from public,anon,authenticated,service_role;

-- Règle prudente sur le titre et l'organisateur du calendrier collecté. Sans correspondance : null (exclu).
create function bcr_app.rating_body_rule(title text,organizer text) returns text
language sql stable set search_path=pg_catalog as $$
  select case
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton canada\M' then 'canada'
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton quebec\M'
      or bcr_sync.norm(coalesce(title,''))~'\mabc\M' then 'quebec'
    when bcr_sync.norm(coalesce(organizer,'')||' '||coalesce(title,''))~'\mrseq\M' then 'rseq'
  end
$$;

-- État d'un tournoi pour la cote. Historique (lot1) : compétitions tirées des classements ABC et canadiens,
-- donc reconnues sauf exclusion explicite.
create function bcr_app.rating_event_v2(p_event uuid,p_historical boolean default false)
returns table(included boolean,body text,decided_by text,title text,organizer text)
language plpgsql stable set search_path=pg_catalog as $$
declare d bcr_app.rating_events; t record; rule text;
begin
  select x.title,x.organizer into t from bcr_sync.tournaments x where x.tid=p_event order by x.batch desc limit 1;
  title:=btrim(t.title); organizer:=btrim(t.organizer);
  select * into d from bcr_app.rating_events where event_id=p_event;
  if found then
    included:=d.included; body:=d.body; decided_by:='admin';
  else
    rule:=bcr_app.rating_body_rule(t.title,t.organizer);
    if rule is not null then included:=true; body:=rule; decided_by:='rule';
    elsif p_historical then included:=true; body:=null; decided_by:='ranking_history';
    else included:=false; body:=null; decided_by:=null; end if;
  end if;
  return next;
end $$;

-- 2. Cotes v2. Même structure que la v1, avec le mixte séparé.
create table bcr_stats.ratings_v2 (
 player text not null references bcr_actif.registre(id_bcr),
 pool text not null check(pool in ('singles','doubles','mixed')),
 period_start date not null, rating double precision not null,
 rd double precision not null check(rd>0 and rd<=350),
 sigma double precision not null check(sigma>0 and sigma<'Infinity'::float8),
 played int not null check(played>0), total int not null check(total>=played),
 primary key(player,pool,period_start),
 check(rating > '-Infinity'::float8 and rating < 'Infinity'::float8)
);
alter table bcr_stats.ratings_v2 enable row level security;
revoke all on bcr_stats.ratings_v2 from public,anon,authenticated;

-- Une cote est provisoire tant que le joueur a moins de 15 matchs dans cette discipline.
create function bcr_stats.provisional_v2(total int) returns boolean
language sql immutable strict parallel safe set search_path=pg_catalog as $$ select total<15 $$;

-- Places retenues par la v2 : discipline classée (étape 8) et tournoi reconnu.
create function bcr_stats.rated_seats_v2()
returns table(player text,tournoi uuid,jour date,rencontre text,pool text,partner text,opponents text[],won boolean)
language sql stable set search_path=pg_catalog,bcr_stats as $$
 with events as materialized (
  select e.tournoi,(bcr_app.rating_event_v2(e.tournoi,e.hist)).included
  from (select tournoi,bool_or(origine='historique') hist from seats_v1 group by tournoi) e
 ), labels as materialized (
  select discipline,per_side,bcr_app.discipline_v1(discipline,per_side)->>'kind' kind
  from (select distinct discipline,jsonb_array_length(roster)/2 per_side from seats_v1) l
 )
 select s.player,s.tournoi,s.jour,s.rencontre,l.kind,s.partner,s.opponents,s.won
 from seats_v1 s
 join events e on e.tournoi=s.tournoi and e.included
 join labels l on l.discipline=s.discipline and l.per_side=jsonb_array_length(s.roster)/2 and l.kind is not null
$$;

-- Recalcul complet de la v2, semaine par semaine (lundi-dimanche, Montréal), mêmes paramètres que la v1.
-- Double et mixte : moyenne d'équipe. Le rival équivalent d'un joueur vaut sa propre cote plus l'écart
-- entre la moyenne adverse et la moyenne de sa paire ; l'attendu est donc celui de la moyenne contre la
-- moyenne. Incertitude du rival : racine de la somme des trois autres variances, divisée par deux.
-- Extension BCR à calibrer sur de vrais tournois avant les classements publics.
create function bcr_stats.refresh_ratings_v2() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare wk date; expected bigint;
begin
 perform pg_advisory_xact_lock(63982572);
 create temporary table if not exists rated_v2 on commit drop as select * from rated_seats_v2() limit 0;
 truncate rated_v2;
 insert into rated_v2 select * from rated_seats_v2();
 select count(*) into expected from rated_v2;
 delete from ratings_v2;
 for wk in select distinct date_trunc('week',jour::timestamp)::date from rated_v2 order by 1 loop
  with games as materialized (
   select * from rated_v2 where date_trunc('week',jour::timestamp)::date=wk
  ), prior as materialized (
   select a.player,a.pool,coalesce(h.rating,1500) r,coalesce(h.sigma,0.06) vol,
    coalesce(idle_rd_v1(h.rd,h.sigma,(wk-h.period_start)/7-1),350) dev,coalesce(h.total,0) n
   from (select distinct g.player,g.pool from games g) a
   left join lateral (
    select * from ratings_v2 h where (h.player,h.pool)=(a.player,a.pool)
     and h.period_start<wk order by h.period_start desc limit 1
   ) h on true
  ), opponents as (
   select m.*,
    case when m.partner is null then o.r
     else me.r+(o.r+op.r)/2-(me.r+part.r)/2 end opp_r,
    case when m.partner is null then o.dev
     else sqrt(o.dev^2+op.dev^2+part.dev^2)/2 end opp_dev
   from games m
   join prior me on (me.player,me.pool)=(m.player,m.pool)
   join prior o on (o.player,o.pool)=(m.opponents[1],m.pool)
   left join prior op on (op.player,op.pool)=(m.opponents[2],m.pool)
   left join prior part on (part.player,part.pool)=(m.partner,m.pool)
  ), periods as (
   select player,pool,array_agg(opp_r order by jour,tournoi,rencontre collate "C") rs,
    array_agg(opp_dev order by jour,tournoi,rencontre collate "C") devs,
    array_agg(won order by jour,tournoi,rencontre collate "C") outcomes
   from opponents group by player,pool
  )
  insert into ratings_v2
  select a.player,a.pool,wk,z.new_r,z.new_rd,z.new_vol,cardinality(p.outcomes),a.n+cardinality(p.outcomes)
  from periods p join prior a using(player,pool)
  cross join lateral period_v1(a.r,a.dev,a.vol,p.rs,p.devs,p.outcomes) z;
 end loop;
 if (select coalesce(sum(played),0) from ratings_v2)<>expected
 then raise exception 'incomplete rating coverage v2'; end if;
 return expected;
end $$;

-- L'actualisation existante (places + v1) est conservée telle quelle ; la v2 suit dans la même transaction.
alter function bcr_stats.refresh_v1() rename to refresh_core_v1;
create function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 return n;
end $$;
revoke all on all functions in schema bcr_stats from public,anon,authenticated;

-- 3. Vues : la v2 devient la version publiée (lue par bcr_profile_v1). Colonnes existantes inchangées.
create or replace view bcr_app.rating_history with (security_invoker=true) as
 select player as id_bcr,pool,period_start,rating,rd,sigma,played,total,'bcr-glicko2-v2'::text as version,
   bcr_stats.provisional_v2(total) as provisional
 from bcr_stats.ratings_v2;
create or replace view bcr_app.ratings with (security_invoker=true) as
 select distinct on(id_bcr,pool,version) *
 from bcr_app.rating_history order by id_bcr,pool,version,period_start desc;

-- Recalcul des instantanés existants. Une installation vide reste non publiée.
do $$ begin
 if exists(select from bcr_stats.snapshot_v1) then perform bcr_stats.refresh_ratings_v2(); end if;
end $$;

-- 4. Historique des cotes v2 (session requise, comme la v1). La réponse donne aussi la cote actuelle.
create function public.bcr_ratings_v2(p_player text,p_pool text,
 p_limit int default 25,p_offset int default 0,p_snapshot timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog set timezone='UTC' as $$
declare stamp timestamptz; cur jsonb;
begin
 stamp:=bcr_stats.page_v1(p_player,p_limit,p_offset,p_snapshot);
 if p_pool is null or p_pool not in ('singles','doubles','mixed')
 then raise exception 'Invalid pool' using errcode='22023'; end if;
 select jsonb_build_object('rating',round(rating::numeric,2),'rd',round(rd::numeric,2),'matches',total,
   'provisional',bcr_stats.provisional_v2(total),'week',period_start) into cur
 from bcr_stats.ratings_v2 where player=p_player and pool=p_pool order by period_start desc limit 1;
 return (
 with page as (
  select period_start,round(rating::numeric,2) rating,round(rd::numeric,2) rd,
         round(sigma::numeric,8) volatility,played,total,bcr_stats.provisional_v2(total) provisional
  from bcr_stats.ratings_v2 where player=p_player and pool=p_pool
  order by period_start desc limit p_limit+1 offset p_offset
 )
 select jsonb_build_object('player',p_player,'snapshot',stamp,'pool',p_pool,'version','bcr-glicko2-v2',
    'provisional_below',15,'current',cur,
    'next_offset',case when count(*)>p_limit then p_offset+p_limit end,
    'items',coalesce((jsonb_agg(page order by period_start desc) - p_limit),'[]'))
 from page);
end $$;

-- 5. Chronologie du profil : périodes de la v2 et mention provisoire. Signature et autres champs inchangés.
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
        'rating',round(rating::numeric,1),'uncertainty',round(rd::numeric,1),'played',played,
        'provisional',bcr_stats.provisional_v2(total))
    from bcr_stats.ratings_v2 where player=p_player
  )
  select coalesce(jsonb_agg(payload order by d desc,kind,ref,item),'[]') into entries from
    (select * from feed order by d desc,kind,ref,item limit p_limit+1 offset p_offset) q;
  return jsonb_build_object('ok',true,'snapshot',stamp,'id_bcr',p_player,
    'items',case when jsonb_array_length(entries)>p_limit then entries-p_limit else entries end,
    'next_offset',case when jsonb_array_length(entries)>p_limit then p_offset+p_limit end);
end $$;

-- 6. Administration des tournois reconnus. L'effet s'applique à la prochaine actualisation des statistiques.
create function public.bcr_admin_rating_events_v1(p_status text default 'pending',p_limit int default 50,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if p_status is null or p_status not in ('pending','included','excluded','all')
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000
    then return bcr_app.match_error('invalid_input'); end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by first_day desc,event),'[]') into result from (
    select e.tournoi event,s.title,s.organizer,e.first_day,e.last_day,e.matches,
      s.included,s.body,s.decided_by,
      case when s.included then 'included' when s.decided_by='admin' then 'excluded' else 'pending' end status
    from (select tournoi,min(jour) first_day,max(jour) last_day,
            count(distinct (jour,rencontre)) matches,bool_or(origine='historique') hist
          from bcr_stats.seats_v1 group by tournoi) e
    cross join lateral bcr_app.rating_event_v2(e.tournoi,e.hist) s
    where p_status='all'
      or p_status=case when s.included then 'included' when s.decided_by='admin' then 'excluded' else 'pending' end
    order by e.first_day desc,e.tournoi limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- include : compte pour la cote (organisme obligatoire). exclude : ne compte pas. reset : retour à la règle.
create function public.bcr_admin_set_rating_event_v1(p_event uuid,p_action text,p_body text default null,p_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare account uuid:=bcr_app.session_user_id(); clean text:=bcr_app.clean_note(p_note);
begin
  if not bcr_app.usage_admin() then return bcr_app.match_error('role_denied'); end if;
  if p_event is null or p_action is null or p_action not in ('include','exclude','reset')
    or (p_action='include' and (p_body is null or p_body not in ('canada','quebec','rseq')))
    or (p_action<>'include' and p_body is not null)
    or (p_note is not null and clean is null)
    then return bcr_app.match_error('invalid_input'); end if;
  if p_action='reset' then
    delete from bcr_app.rating_events where event_id=p_event;
  else
    if not exists(select from bcr_stats.seats_v1 where tournoi=p_event)
      and not exists(select from bcr_sync.tournaments where tid=p_event)
      then return bcr_app.safety_error('event_unavailable'); end if;
    insert into bcr_app.rating_events as r(event_id,included,body,note,decided_by)
      values(p_event,p_action='include',p_body,clean,account)
    on conflict(event_id) do update set included=excluded.included,body=excluded.body,note=excluded.note,
      decided_by=excluded.decided_by,decided_at=clock_timestamp();
  end if;
  return jsonb_build_object('ok',true,'event',p_event,'action',p_action,'applies_at_next_refresh',true);
end $$;

-- 7. Privilèges.
revoke all on function bcr_app.rating_body_rule(text,text),bcr_app.rating_event_v2(uuid,boolean),
  public.bcr_ratings_v2(text,text,int,int,timestamptz),
  public.bcr_admin_rating_events_v1(text,int,int),
  public.bcr_admin_set_rating_event_v1(uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.bcr_ratings_v2(text,text,int,int,timestamptz),
  public.bcr_admin_rating_events_v1(text,int,int),
  public.bcr_admin_set_rating_event_v1(uuid,text,text,text) to authenticated;
