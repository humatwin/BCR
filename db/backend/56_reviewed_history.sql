-- 56 • Production : valider les rencontres du premier import (lot1) confirmées par tournamentsoftware.
-- Une transaction, après 53. Sans effet sur staging, qui n'a pas de lot1.
-- `eligible_v1` n'accepte une rencontre `lot1-…` que si `reviewed_rosters` contient sa preuve. Cette table était vide
-- en production, donc aucune rencontre du premier import ne comptait dans les pourcentages, cotes et classements.
-- La preuve est une observation tournamentsoftware indépendante, déjà collectée, qui donne exactement :
--   le même tournoi, le même jour, le même tableau, les mêmes numéros de membre dans le même ordre (jamais le nom
--   seul), les mêmes manches et le même gagnant, sans statut spécial ni autre version de la page.
-- La correspondance doit être unique dans les deux sens. Tout le reste demeure de côté.
-- Le calcul se fait ensuite, dans une transaction distincte : select bcr_stats.refresh_v1();
-- Retrait : db/rollback/56_reviewed_history.down.sql.
with lot as materialized (
  select m.tournoi,m.jour,m.rencontre,m.discipline,m.manches,m.vainqueur,m.joueurs,
    (select jsonb_agg(split_part(g.cle_interne,'|',2) order by x.pos)
       from jsonb_array_elements_text(m.joueurs) with ordinality x(id,pos)
       join bcr_actif.registre g on g.id_bcr=x.id and g.cle_interne ~ '^member[|][A-Z]{2,3}[0-9]{1,12}$') membres
  from bcr_actif.matchs_lies m
  where m.origine='historique' and m.rencontre ~ '^lot1-[0-9]+$'
), page as materialized (
  select o.tid,o.j,o.ref,o.detail from bcr_actif.observations o
  where o.etat='historique' and o.detail->'special'='false'::jsonb
    and not exists(select from bcr_actif.observations b
      where b.tid=o.tid and b.ref=o.ref and (b.j,b.version) is distinct from (o.j,o.version))
), pair as (
  select l.*,p.ref,
    count(*) over(partition by l.tournoi,l.jour,l.rencontre) pages,
    count(*) over(partition by p.tid,p.j,p.ref) lots
  from lot l join page p on p.tid=l.tournoi and p.j=l.jour and p.detail->>'tableau'=l.discipline
    and p.detail->'membres'=l.membres and p.detail->'score'=l.manches and p.detail->>'gagnant'=l.vainqueur
  where jsonb_array_length(l.membres)=jsonb_array_length(l.joueurs)
)
insert into bcr_stats.reviewed_rosters(tournoi,jour,rencontre,joueurs,evidence_ref)
select tournoi,jour,rencontre,joueurs,'tournamentsoftware:'||ref||' (migration 56)' from pair
where pages=1 and lots=1
on conflict(tournoi,jour,rencontre) do nothing;
