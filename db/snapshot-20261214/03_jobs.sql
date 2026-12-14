-- Historical schedule only. Requires pg_cron and the baseline feeds.
-- Already installed. Do not enable network jobs on a staging restore.
BEGIN;
SELECT cron.schedule('bcr-ca-calendar','10 4,10,16,22 * * *',$q$select bcr_sync.refresh_feed('ca');$q$);
SELECT cron.schedule('bcr-qc-abc','25 10 * * *',$q$select bcr_sync.refresh_feed('qc');$q$);
SELECT cron.schedule('bcr-actifs-bilan','40 10 * * *','select bcr_actif.actualiser()');
SELECT cron.schedule('bcr-matchs-ca','* * * * *','select bcr_actif.collecter()');
SELECT cron.schedule('bcr-identites','*/5 * * * *','select pg_advisory_xact_lock(63982571); select bcr_actif.rapprocher();');
COMMIT;
