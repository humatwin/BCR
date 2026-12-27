-- 64 • Recalcul des statistiques : mêmes résultats, sans relire tout le registre pour chaque match. Requiert 05 et 42.
-- Une transaction. Seules la vue eligible_v1 et la fonction rankings_at_v1 changent, dans leur façon de lire.
--  1. eligible_v1 : PostgreSQL suppose qu'un match a 100 joueurs et relisait donc le registre entier pour en trouver
--     2 à 4, une ou deux fois par match. Chaque joueur est maintenant lu par sa clé (id_bcr, clé primaire).
--     Les journées du premier import (lot1) sont listées une fois, au lieu d'être cherchées pour chaque match.
--  2. rankings_at_v1 : l'âge d'un tableau est calculé une fois par tableau, au lieu d'une fois par ligne
--     (« offset 0 » empêche PostgreSQL de déplacer ce calcul). La fonction sert deux fois par actualisation.
-- Règles, colonnes, ordre, droits et tâches planifiées inchangés. Aucune donnée touchée.
-- Retrait : db/rollback/64_stats_refresh.down.sql.
set local search_path=pg_catalog;
do $$ begin
  if md5(pg_get_viewdef('bcr_stats.eligible_v1'::regclass))<>'5566c99bebca3cd217c3213567ab8f55'
    or (select md5(prosrc) from pg_proc where oid='bcr_stats.rankings_at_v1(date)'::regprocedure)<>'82add08dd5dff6c1e3fb90d493cc5d1e'
  then raise exception 'eligible_v1 ou rankings_at_v1 a changé. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

create or replace view bcr_stats.eligible_v1 with (security_invoker=true) as
with candidates as (
 select m.*, array(select value from jsonb_array_elements_text(joueurs) order by value) roster
 from bcr_actif.matchs_lies m
 where jour<=(now() at time zone 'America/Toronto')::date and btrim(discipline)<>''
 and (
   select bool_and((hi=21 and lo<=19) or (hi between 22 and 30 and hi-lo=2) or (hi=30 and lo=29))
       or bool_and((hi=15 and lo<=13) or (hi between 16 and 21 and hi-lo=2) or (hi=21 and lo=20))
   from jsonb_array_elements(manches) game
   cross join lateral (select greatest((game->>0)::int,(game->>1)::int) hi,
                              least((game->>0)::int,(game->>1)::int) lo) pts
 )
 and not exists (
   select from jsonb_array_elements_text(joueurs) p(id)
   where coalesce((select r.cle_interne from bcr_actif.registre r where r.id_bcr=p.id)
     !~ '^member[|][A-Z]{2,3}[0-9]{1,12}$',true)
 )
 and (
  (origine='historique' and rencontre ~ '^lot1-[0-9]+$' and exists (
    select from bcr_stats.reviewed_rosters a where (a.tournoi,a.jour,a.rencontre,a.joueurs)
       =(m.tournoi,m.jour,m.rencontre,m.joueurs)
  ))
  or (origine='collecte' and exists (
    select from bcr_actif.resultats r
    join bcr_actif.reception e on e.id=r.reception
    where (r.tournoi,r.jour,'off-'||r.ref)=(m.tournoi,m.jour,m.rencontre)
      and e.source='Tournamentsoftware' and e.etat='intégré'
      and (e.tournoi,e.jour,e.ref,e.discipline,e.joueurs,e.manches)
          =(r.tournoi,r.jour,r.ref,r.discipline,r.joueurs,r.manches)
      and not exists (select from bcr_actif.reception x where x.tournoi=r.tournoi
                      and x.ref=r.ref and x.etat='à vérifier')
      and exists (
        select from bcr_actif.observations o
        where (o.tid,o.j,o.ref)=(r.tournoi,r.jour,r.ref)
        group by o.tid,o.j,o.ref
        having bool_or(o.etat='intégré')
        and bool_and((o.etat in ('intégré','doublon') and o.detail->'score'=r.manches
          and o.detail->>'tableau'=r.discipline and o.detail->>'gagnant'=r.vainqueur
          and o.detail->'special'='false'::jsonb
          and o.detail->'membres'=(select jsonb_agg(split_part(k.cle,'|',2) order by k.pos) from (
            select j.pos,(select g.cle_interne from bcr_actif.registre g where g.id_bcr=j.id) cle
            from jsonb_array_elements_text(r.joueurs) with ordinality j(id,pos) offset 0) k
            where k.cle is not null)) is true)
      )
      and (r.tournoi,r.jour) not in (select h.tournoi,h.jour from bcr_actif.participations h
                       where h.rencontre like 'lot1-%')
  ))
 )
), screened as (
 select *, count(*) over(partition by tournoi,jour,discipline,roster,coalesce(tour,'')) copies
 from candidates
)
select * from screened where copies=1;

do $$
declare f constant regprocedure:='bcr_stats.rankings_at_v1(date)'; def text:=pg_get_functiondef(f);
  o constant text:='where jour between (p_day-interval ''12 months'')::date and p_day) x) l';
  n constant text:='where jour between (p_day-interval ''12 months'')::date and p_day offset 0) x offset 0) l';
begin
  if length(def)-length(replace(def,o,''))<>length(o) then
    raise exception 'Repère introuvable ou répété dans rankings_at_v1().' using errcode='55000'; end if;
  execute replace(def,o,n);
end $$;

do $$ begin
  if md5(pg_get_viewdef('bcr_stats.eligible_v1'::regclass))<>'fb496eaff43a2b5b534856cde63312c0'
    or (select md5(prosrc) from pg_proc where oid='bcr_stats.rankings_at_v1(date)'::regprocedure)<>'d58ecea3358f24f1e6f664e8748358c0'
  then raise exception 'Le résultat de la migration 64 diffère de la version testée.' using errcode='55000'; end if;
end $$;
