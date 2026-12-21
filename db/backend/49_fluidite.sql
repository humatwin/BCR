-- Migration 49 • Fluidité du backend, sans changement de comportement (staging).
-- Demande du propriétaire du 2026-12-21 : améliorer la fluidité et l'expérience sans changer les fonctions ni le
-- frontend. Aucune RPC, aucun contrat JSON, aucune table ni aucun droit ne change. Deux corrections internes :
--
-- 1. bcr_actif.rapprocher() (pg_cron toutes les 5 minutes sur staging, migration 43) prenait 19,5 s en moyenne et
--    jusqu'à 30 s : sa requête de choix des identités comparait chaque candidat à tous les autres (12 128 × 9 304
--    paires, 53 millions de comparaisons) parce que chaque NOT EXISTS portait un OR de deux égalités, que PostgreSQL
--    ne peut pas joindre par hachage. Chaque NOT EXISTS (A or B) devient NOT EXISTS (A) and NOT EXISTS (B), ce qui
--    est logiquement identique (une ligne rend « A or B » vrai si et seulement si elle rend A vrai ou B vrai, NULL
--    compris). Mesure sur staging : 23,6 s → 0,26 s, mêmes 1 102 choix, aucune différence dans les deux sens.
--    Effet secondaire utile : rapprocher() et la collecte en direct (collecter_principaux, chaque minute) partagent
--    le verrou 63982571 ; pendant les 20 s de rapprocher(), la lecture des matchs en cours était sautée.
--
-- 2. Les classements (bcr_rankings_v1, « Ma position », carte de partage, classement national) appelaient des
--    fonctions SQL imbriquées : ranking_item → ranking_member → division_card → division_name, et
--    national_item → national_players. Une fonction SQL avec SET search_path n'est jamais intégrée à la requête
--    appelante et, appelée depuis une autre fonction, elle est ré-analysée et re-planifiée à chaque ligne (environ
--    190 lectures du catalogue par ligne de classement). Ces six fonctions passent en plpgsql, qui garde ses plans
--    pour la session. Même requête, mêmes paramètres, même search_path, même volatilité ; le résultat est la
--    première ligne de la requête, ou NULL sans ligne, exactement comme une fonction SQL. « #variable_conflict
--    use_column » reproduit la règle des fonctions SQL : un nom de colonne l'emporte sur un nom de paramètre.
--    Mesure sur staging (page de 50) : simple messieurs 244 → 66 ms, double messieurs 341 → 102 ms, mixte Québec
--    342 → 107 ms ; classement national 31 → 25 ms ; réponses identiques octet pour octet.
--
-- Les droits (EXECUTE refusé à anon et authenticated) et le propriétaire sont conservés par CREATE OR REPLACE.
-- Production non concernée : rapprocher() y a la même requête lente, à corriger seulement avec une autorisation
-- distincte du propriétaire.

do $$ begin
  if to_regprocedure('bcr_app.ranking_member(text,text)') is null or to_regprocedure('bcr_app.division_card(text,text)') is null
    or to_regprocedure('bcr_app.national_item(bcr_sync."national")') is null or to_regprocedure('bcr_actif.rapprocher()') is null
    then raise exception 'Migrations 18, 22, 42 et 43 requises' using errcode='55000'; end if;
  if (select l.lanname from pg_proc p join pg_language l on l.oid=p.prolang
      where p.oid='bcr_app.ranking_item(bcr_stats.rankings_v1)'::regprocedure)='plpgsql'
    then raise exception 'Migration 49 déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Rapprochement des identités : même fonction, seule la requête de choix est réécrite.
create or replace function bcr_actif.rapprocher()
 returns jsonb
 language plpgsql
 set search_path to 'pg_catalog', 'bcr_actif'
as $function$
declare m record; p record; u text; ids jsonb; e text; created int:=0; n int:=0; k int; rejected int:=0; begin
if not pg_try_advisory_xact_lock(63982571) then return jsonb_build_object('busy',true);end if;
if not exists(select from observations where etat='identités à rapprocher' and j>=current_date-14) then return '{}'::jsonb;end if;
-- Migration 49 : chaque NOT EXISTS (A or B) est scindé en deux NOT EXISTS, joignables par hachage.
create temporary table if not exists bcr_choices_01 on commit drop as
with c as materialized (select * from candidats),r as materialized (select cle_interne,id_bcr,nom_cle(nom) cle from registre),ab as materialized (select member_no,nom_cle(split_part(full_name,',',2)||' '||split_part(full_name,',',1)) cle from bcr_sync.current_abc where full_name like '%,%')
select distinct x.num,x.cle,min(x.nom) nom from c x where x.num ~ '^[A-Z]{2,3}[0-9]{1,12}$' and length(x.cle)>=4 and x.nom like '% %' and x.nom !~ '[<>#]'
 and not exists(select from c b where b.num=x.num and b.cle<>x.cle) and not exists(select from c b where b.cle=x.cle and b.num<>x.num)
 and not exists(select from r where r.cle=x.cle and r.cle_interne<>'member|'||x.num) and not exists(select from r where r.cle_interne='member|'||x.num and r.cle<>x.cle)
 and not exists(select from ab where ab.member_no=x.num and ab.cle<>x.cle) and not exists(select from ab where ab.cle=x.cle and ab.member_no<>x.num)
 group by x.num,x.cle;
for m in select o.* from observations o where o.etat='identités à rapprocher' and o.j>=current_date-14 and not exists(select from observations b where b.tid=o.tid and b.j=o.j and b.ref=o.ref and b.version<>o.version) and not exists(select from participations a where a.tournoi=o.tid and a.jour=o.j and a.rencontre like 'lot1-%') order by o.j desc,o.tid,o.ref loop
ids:='[]';k:=0;
begin
for p in select c.num,t.nom from candidats c join pg_temp.bcr_choices_01 t using(num,cle) where c.tid=m.tid and c.j=m.j and c.ref=m.ref and c.version=m.version order by i loop
select id_bcr into u from registre where cle_interne='member|'||p.num;
if u is null then insert into registre(nom,cle_interne) values(p.nom,'member|'||p.num) returning id_bcr into u;k:=k+1;end if;ids:=ids||jsonb_build_array(u);end loop;
if jsonb_array_length(ids)<>jsonb_array_length(m.detail->'membres') then raise exception using errcode='BCR01';end if;
insert into reception(source,tournoi,jour,ref,discipline,joueurs,manches) values('Tournamentsoftware',m.tid,m.j,m.ref,m.detail->>'tableau',ids,m.detail->'score') returning etat into e;
if e not in ('intégré','doublon') then raise exception using errcode='BCR01';end if;
update observations set etat=e where tid=m.tid and j=m.j and ref=m.ref and version=m.version;created:=created+k;n:=n+1;
exception when sqlstate 'BCR01' then rejected:=rejected+1;end;
end loop;return jsonb_build_object('profils',created,'traites',n,'en_attente',rejected);end $function$;

-- 2. Fonctions des classements en plpgsql : corps identiques à 18, 22 et 42.
create or replace function bcr_app.division_name(p_version text, p_tier integer)
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
 select jsonb_build_object('fr',name_fr,'en',name_en) from bcr_stats.division_tiers where version=p_version and tier=p_tier
  loop return _bcr_r; end loop;
  return null;
end
$function$;

create or replace function bcr_app.division_card(p_player text, p_pool text)
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
 select jsonb_build_object('version',v.version,'tier',d.tier,'name',bcr_app.division_name(v.version,d.tier),
   'min_rating',t.min_rating,'rating',d.rating,
   'demotion_below',case when d.tier>1 then t.min_rating-v.demotion_buffer end,
   'since',(select min(s.period_start) from bcr_stats.divisions_v1 s
     where s.version=v.version and s.player=p_player and s.pool=p_pool
       and s.period_start>coalesce((select max(o.period_start) from bcr_stats.divisions_v1 o
         where o.version=v.version and o.player=p_player and o.pool=p_pool and o.tier<>d.tier),'-infinity'::date)),
   'next',(select jsonb_build_object('tier',x.tier,'name',jsonb_build_object('fr',x.name_fr,'en',x.name_en),
       'min_rating',x.min_rating,'points_to_go',x.min_rating-d.rating)
     from bcr_stats.division_tiers x where x.version=v.version and x.tier=d.tier+1))
 from bcr_stats.division_versions v
 join lateral (select s.tier,s.rating from bcr_stats.divisions_v1 s
   where s.version=v.version and s.player=p_player and s.pool=p_pool order by s.period_start desc limit 1) d on true
 join bcr_stats.division_tiers t on t.version=v.version and t.tier=d.tier
 where v.active
  loop return _bcr_r; end loop;
  return null;
end
$function$;

create or replace function bcr_app.ranking_member(p_player text, p_pool text)
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
  select jsonb_build_object('id_bcr',p_player,'name',(select nom from bcr_actif.registre where id_bcr=p_player),
    'province',(select province from bcr_stats.ranking_players_v1 where player=p_player),
    'rating',(select round(v.rating::numeric,1) from bcr_stats.ratings_v2 v where v.player=p_player and v.pool=p_pool
      order by v.period_start desc limit 1),
    'division',bcr_app.division_card(p_player,p_pool))
  loop return _bcr_r; end loop;
  return null;
end
$function$;

create or replace function bcr_app.ranking_item(r bcr_stats.rankings_v1)
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
  with m as (
    select bcr_app.ranking_member(x.p,bcr_stats.board_pool_v1(r.board)) j
    from unnest(array[r.player,r.partner]) x(p) where x.p is not null
  ), ordered as (
    select coalesce(jsonb_agg(j order by j->>'name' collate "C",j->>'id_bcr' collate "C"),'[]') players from m
  )
  select jsonb_build_object('rank',r.rank,'previous_rank',r.previous_rank,
    'movement',case when r.previous_rank is null then 'new' when r.previous_rank>r.rank then 'up'
      when r.previous_rank<r.rank then 'down' else 'same' end,
    'kind',case when r.partner is null then 'player' else 'pair' end,
    'id_bcr',case when r.partner is null then r.player else o.players->0->>'id_bcr' end,
    'name',case when r.partner is null then (select nom from bcr_actif.registre where id_bcr=r.player)
      else (o.players->0->>'name')||' / '||(o.players->1->>'name') end,
    'province',case when r.partner is null then (select province from bcr_stats.ranking_players_v1 where player=r.player)
      when o.players->0->>'province'=o.players->1->>'province' then o.players->0->>'province' end,
    'players',case when r.partner is null then null else o.players end,
    'rating',round(r.rating::numeric,1),'uncertainty',round(r.rd::numeric,1),
    'matches',r.matches,'last_week',r.last_week,
    'division',case when r.board in ('OM','OW') or r.partner is not null then null
      else bcr_app.division_card(r.player,bcr_stats.board_pool_v1(r.board)) end)
  from ordered o
  loop return _bcr_r; end loop;
  return null;
end
$function$;

create or replace function bcr_app.national_players(n bcr_sync."national")
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
  select coalesce(jsonb_agg(jsonb_build_object('name',x.name,
      'province',case when substring(mb from '^([A-Z]{2})') in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')
        then substring(mb from '^([A-Z]{2})') end,
      'id_bcr',(select d.id_bcr from bcr_app.directory d where d.cle_interne='member|'||mb
        and bcr_actif.nom_cle(d.nom)=bcr_actif.nom_cle(x.name)))
    order by x.o),'[]')
  from unnest(n.names) with ordinality x(name,o)
  left join lateral (select n.members[x.o] mb) y on cardinality(n.members)=cardinality(n.names)
  loop return _bcr_r; end loop;
  return null;
end
$function$;

create or replace function bcr_app.national_item(n bcr_sync."national")
 returns jsonb language plpgsql stable set search_path to 'pg_catalog'
as $function$
#variable_conflict use_column
declare _bcr_r jsonb;
begin
  for _bcr_r in
  select jsonb_build_object('rank',n.rank,'previous_rank',n.previous_rank,
    'movement',case when n.previous_rank is null then 'new' when n.previous_rank>n.rank then 'up'
      when n.previous_rank<n.rank then 'down' else 'same' end,
    'points',n.points,'tournaments',n.tournaments,'clubs',to_jsonb(n.clubs),'players',bcr_app.national_players(n))
  loop return _bcr_r; end loop;
  return null;
end
$function$;

comment on function bcr_actif.rapprocher() is
  'Migration 49 : requête de choix des identités réécrite (NOT EXISTS scindés), même résultat, 23 s → 0,3 s sur staging.';
comment on function bcr_app.ranking_item(bcr_stats.rankings_v1) is
  'Migration 49 : plpgsql pour garder les plans en session ; même requête et même résultat que la version SQL de 42.';
