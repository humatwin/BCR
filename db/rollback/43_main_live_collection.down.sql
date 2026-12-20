-- Retrait de 43 : arrête les trois tâches de staging et retire les fonctions. Les journées, observations et matchs
-- déjà lus restent (ce sont des données de la source, au même titre que la reprise de l'historique).
do $$ begin
  perform cron.unschedule(jobname) from cron.job
  where jobname in ('bcr-staging-principaux-matchs','bcr-staging-identites','bcr-staging-stats');
end $$;
drop function bcr_actif.collecter_principaux(),
  bcr_actif.principaux_appliquer(uuid,date,integer,text,timestamp),
  bcr_actif.principaux_planifier(date),
  bcr_stats.refresh_if_new_v1();
