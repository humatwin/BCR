-- Retrait de 36 sur staging : retire la tâche, puis pg_cron s'il n'y a plus aucune tâche.
select cron.unschedule(jobid) from cron.job where jobname='bcr-staging-upcoming-14d';
do $$ begin
  if not exists(select from cron.job) then drop extension pg_cron; end if;
end $$;
