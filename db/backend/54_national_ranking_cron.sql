-- 54 • Collecte hebdomadaire du classement Badminton Canada. Production seulement, après 18.
-- Chaque mercredi à 10 h UTC : 5 h à Montréal en hiver, 6 h en été.
-- Même édition : rien n'est relu. Lecture refusée : la version précédente reste affichée.
do $$ begin
  if to_regprocedure('bcr_sync.refresh_national()') is null
  then raise exception 'La migration 18 doit être installée avant 54' using errcode='55000'; end if;
  if exists(select from cron.job where jobname='bcr-national-weekly')
  then raise exception '54 est déjà installée' using errcode='55000'; end if;
  perform cron.schedule('bcr-national-weekly','0 10 * * 3','select bcr_sync.refresh_national();');
end $$;
