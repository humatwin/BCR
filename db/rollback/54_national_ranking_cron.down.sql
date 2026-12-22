-- Retrait de 54 : arrête la collecte hebdomadaire. Le classement déjà publié reste affiché.
select cron.unschedule('bcr-national-weekly');
