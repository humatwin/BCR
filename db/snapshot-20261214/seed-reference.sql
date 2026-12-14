-- Reference only. Historical one-off bootstrap, never rerun on an existing registry.
-- Requires the original private lot.csv loaded into bcr_actif.lot after 01_tables.
BEGIN;
INSERT INTO bcr_actif.registre(id_bcr,nom,cle_interne)
SELECT id_bcr,nom,profil->>'cle_interne' FROM bcr_actif.lot;
INSERT INTO bcr_actif.participations(tournoi,jour,rencontre,cote,place,id_bcr,nom,cle_locale,membre_propose,methode,nature)
SELECT (x->>0)::uuid,(x->>1)::date,'lot1-'||(x->>2),x->>3,(x->>4)::smallint,id_bcr,x->>5,x->>6,x->>7,x->>8,x->>9
FROM bcr_actif.lot CROSS JOIN LATERAL jsonb_array_elements(activites) x;
INSERT INTO bcr_actif.frequences VALUES
('classement_abc',86400,86400,'planifié'),('classement_canada',86400,86400,'accès requis'),
('profils_bcr',86400,86400,'bilan planifié'),('tournois',21600,21600,'planifié'),
('inscriptions',3600,3600,'accès requis'),('tableaux',600,600,'accès requis'),
('horaires',60,300,'partiel via pages de matchs'),
('resultats',30,60,'collecte partagée, 1 journée par minute'),('pointage',NULL,NULL,'flux requis');
COMMIT;
-- Original scores.csv was separately loaded into scores_lot1. No player data is in Git.
