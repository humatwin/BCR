-- Retrait de 48. Les photos restent dans la file : reprise manuelle par `node media/server.mjs process`.
select cron.unschedule('bcr-staging-media-process');
drop function bcr_app.media_process_wake();
drop table bcr_app.media_process_settings;
