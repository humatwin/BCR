-- 36 • pg_cron sur staging et relance quotidienne des tournois à venir (fonction de 26, PR 16). STAGING SEULEMENT.
-- Appliquée sur BCR-staging le 2026-12-19 (version 20261219023121, nom « enable_cron_for_staging_upcoming_events »), travail fait hors dépôt puis rapatrié le 2026-12-20.
-- Le texte sous la ligne « ---- SQL appliqué ---- » est identique à l’octet près à supabase_migrations.schema_migrations (md5 7d188557c6117e24b09d7a258ab9f9b2).
-- ---- SQL appliqué ----
create extension if not exists pg_cron;
-- ---- Planification exécutée à part sur staging (hors migration), reproduite ici ----
-- Tâche n° 1, active, 10 h 40 UTC chaque jour (5 h 40 à Montréal en hiver). Lecture publique de tournamentsoftware,
-- au plus 40 requêtes espacées d'une seconde. Jamais en production : la production a ses propres tâches bcr-*.
do $$ begin
  if not exists(select from cron.job where jobname='bcr-staging-upcoming-14d') then
    perform cron.schedule('bcr-staging-upcoming-14d','40 10 * * *','select bcr_sync.upcoming_refresh(14);');
  end if;
end $$;
