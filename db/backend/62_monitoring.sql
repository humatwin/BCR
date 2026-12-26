-- 62 • Pannes : détection toutes les 5 minutes, historique pour le site admin et courriels d'alerte.
-- Demande du propriétaire (2026-12-26). Une transaction après 52. Voir docs/alertes-pannes.md.
--  1. pg_cron réveille la fonction Edge bcr-monitor (bcr_app.monitor_wake).
--  2. La fonction ouvre le passage (bcr_monitor_begin_v1 : contrôles faits en base), essaie les lectures
--     publiques de l'app, lit les erreurs récentes dans les journaux, puis rend compte (bcr_monitor_report_v1).
--  3. Elle envoie les courriels réservés et note le résultat (bcr_monitor_mail_v1).
--  Si la fonction ne répond pas, le réveil fait lui-même les contrôles en base et ouvre une panne.
-- Aucun droit client sur les tables. Lecture par l'administrateur en 2FA seulement.
do $$ begin
  if to_regprocedure('public.bcr_admin_session_v1()') is null or to_regclass('bcr_app.cleanup_tasks') is null
  then raise exception '62 exige 38 et 52' using errcode='55000'; end if;
  if to_regclass('cron.job') is null
    or to_regprocedure('extensions.http_post(character varying,character varying,character varying)') is null
  then raise exception 'pg_cron et http requis' using errcode='55000'; end if;
  if to_regclass('bcr_app.incidents') is not null then raise exception '62 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Tables.
create table bcr_app.incidents (
  incident_id bigint generated always as identity primary key,
  key text not null check(length(key) between 3 and 200),
  scope text not null check(scope in ('base','probe','app','test')),
  severity text not null check(severity in ('critical','warning')),
  title text not null check(length(title) between 1 and 200),
  impact text not null,
  action text not null,
  details jsonb not null default '[]' check(jsonb_typeof(details)='array'), -- [[libellé, valeur], …], dans l'ordre d'affichage
  occurrences integer not null default 1,
  opened_at timestamptz not null default clock_timestamp(),
  last_seen_at timestamptz not null default clock_timestamp(),
  last_event_at timestamptz,
  closed_at timestamptz
);
create unique index incidents_open on bcr_app.incidents(key) where closed_at is null;
create index incidents_recent on bcr_app.incidents(opened_at desc);
create index incidents_by_key on bcr_app.incidents(key,closed_at desc);

create table bcr_app.incident_mails (
  incident_id bigint not null references bcr_app.incidents on delete cascade,
  phase text not null check(phase in ('open','close')),
  next_at timestamptz not null default clock_timestamp(),
  attempts integer not null default 0,
  sent_at timestamptz,
  code text check(code is null or code ~ '^[a-z0-9_]{1,40}$'),
  primary key(incident_id,phase)
);
create index incident_mails_due on bcr_app.incident_mails(next_at) where sent_at is null;

create table bcr_app.monitor_settings (
  id boolean primary key default true check(id),
  enabled boolean not null default true,
  service_url text not null check(service_url ~ '^https://[a-z0-9.-]+$'),
  -- L'adresse n'est pas écrite ici : ce dépôt est public. Elle est posée à l'installation.
  mail_to text check(mail_to is null or mail_to ~ '^[^@[:space:],;<>]+@[^@[:space:],;<>]+\.[a-z]+$'),
  mail_daily_cap integer not null default 20 check(mail_daily_cap between 1 and 50),
  -- Sources lues en continu et âge maximal, en heures, de leur dernière lecture acceptée.
  sources jsonb not null default '{}' check(jsonb_typeof(sources)='object'),
  database_limit_mb integer not null default 500,
  signup_mail_limit integer not null default 100,
  begun_at timestamptz, reported_at timestamptz, logs_until timestamptz,
  logs_state text check(logs_state is null or logs_state ~ '^[a-z0-9_]{1,40}$'),
  mail_state text check(mail_state is null or mail_state ~ '^[a-z0-9_]{1,40}$'),
  wake_at timestamptz, wake_status text
);
-- Valeurs du staging. En production : adresse du projet et sources {"qc":26,"ca":26,"ts":26,"bc":194}.
insert into bcr_app.monitor_settings(service_url,sources) values('https://tfhofsevbgrdeypryuqk.supabase.co','{"ts":26}');

alter table bcr_app.incidents enable row level security;
alter table bcr_app.incident_mails enable row level security;
alter table bcr_app.monitor_settings enable row level security;
revoke all on bcr_app.incidents,bcr_app.incident_mails,bcr_app.monitor_settings from public,anon,authenticated,service_role;

-- 2. Outils.
create function bcr_app.monitor_time(t timestamptz) returns text
language sql stable set search_path=pg_catalog as $$
  select coalesce(to_char(t at time zone 'America/Toronto','YYYY-MM-DD HH24"h"MI'),'jamais') $$;

-- Retard toléré depuis la dernière réussite, selon l'horaire pg_cron.
create function bcr_app.cron_grace(p_schedule text) returns interval
language sql immutable set search_path=pg_catalog as $$
  select case
    when p_schedule ~ '^\* \* \* \* \*$' then interval '15 minutes'
    when p_schedule ~ '^\*/[0-9]+ \* \* \* \*$'
      then greatest(interval '20 minutes',4*make_interval(mins=>substring(p_schedule from '^\*/([0-9]+)')::int))
    when split_part(p_schedule,' ',5)<>'*' then interval '8 days'
    when split_part(p_schedule,' ',3)<>'*' then interval '32 days'
    else interval '26 hours' end $$;

create function bcr_app.finding(p_key text,p_severity text,p_title text,p_impact text,p_action text,p_details jsonb) returns jsonb
language sql immutable set search_path=pg_catalog as $$
  select jsonb_build_object('key',p_key,'severity',p_severity,'title',left(p_title,200),'impact',p_impact,'action',p_action,
    'details',p_details) $$;

create function bcr_app.job_impact(p_job text) returns text
language sql immutable set search_path=pg_catalog as $$
  select case
    when p_job ~ 'matchs' then 'Les nouveaux résultats de tournoi n''arrivent plus dans l''app.'
    when p_job ~ 'identites' then 'Les nouveaux matchs ne sont plus reliés aux fiches des joueurs.'
    when p_job ~ 'stats' then 'Les cotes, les classements et les statistiques ne se mettent plus à jour.'
    when p_job ~ 'journal' then 'Le Journal BCR peut ne pas être annoncé à l''heure.'
    when p_job ~ 'upcoming|calendar' then 'La liste des tournois à venir ne se met plus à jour.'
    when p_job ~ 'qc-abc|national' then 'Un classement officiel affiché dans l''app ne se met plus à jour.'
    when p_job ~ 'media' then 'Les nouvelles photos restent en attente de traitement.'
    when p_job ~ 'cleanup' then 'Les fichiers des comptes supprimés ne sont plus effacés.'
    when p_job ~ 'monitor' then 'La surveillance des pannes ne fonctionne plus normalement.'
    else 'Une tâche automatique du serveur ne se fait plus.' end $$;

-- 3. Contrôles faits en base. Chaque élément rendu est une panne en cours.
create function bcr_app.monitor_findings() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare s bcr_app.monitor_settings; found jsonb:='[]'; r record; n bigint; at timestamptz; moment timestamptz:=clock_timestamp();
begin
  select * into strict s from bcr_app.monitor_settings where id;

  -- Tâches planifiées : échec récent, ou aucune réussite depuis trop longtemps.
  for r in
    with runs as (
      select jobid,status,start_time,return_message,
        row_number() over(partition by jobid order by runid desc) k
      from cron.job_run_details where status in ('succeeded','failed'))
    select j.jobname,j.schedule,j.command,
      max(x.start_time) filter(where x.status='succeeded') good,
      max(x.start_time) filter(where x.status='failed') bad,
      min(x.start_time) first_run,
      count(*) filter(where x.status='failed' and x.start_time>moment-interval '24 hours') bad_24h,
      bool_or(x.k=1 and x.status='failed') last_failed,
      (array_agg(left(x.return_message,500) order by x.k) filter(where x.status='failed'))[1] message
    from cron.job j join runs x using(jobid)
    where j.active and j.jobname like 'bcr-%' group by j.jobid,j.jobname,j.schedule,j.command
  loop
    if r.last_failed or r.bad>moment-interval '15 minutes' then
      found:=found||bcr_app.finding('job:'||r.jobname,case when r.last_failed then 'critical' else 'warning' end,
        'La tâche '||r.jobname||' a échoué',bcr_app.job_impact(r.jobname),
        'Ouvre « Santé de la collecte » pour voir les dernières exécutions. Si l''échec se répète, transmets ce message à Claude.',
        jsonb_build_array(jsonb_build_array('Message d''erreur',coalesce(r.message,'aucun')),
          jsonb_build_array('Dernier échec',bcr_app.monitor_time(r.bad)),
          jsonb_build_array('Dernière réussite',bcr_app.monitor_time(r.good)),
          jsonb_build_array('Échecs en 24 h',r.bad_24h::text),
          jsonb_build_array('Horaire (UTC)',r.schedule),jsonb_build_array('Commande',left(r.command,300))));
    elsif coalesce(r.good,r.first_run)<moment-bcr_app.cron_grace(r.schedule) then
      found:=found||bcr_app.finding('job:'||r.jobname,'critical','La tâche '||r.jobname||' ne s''exécute plus',
        bcr_app.job_impact(r.jobname),
        'Le planificateur de la base est peut-être arrêté. Transmets ce message à Claude.',
        jsonb_build_array(jsonb_build_array('Dernière réussite',bcr_app.monitor_time(r.good)),
          jsonb_build_array('Horaire (UTC)',r.schedule),jsonb_build_array('Commande',left(r.command,300))));
    end if;
  end loop;

  -- Sources externes : la tâche peut réussir alors que la page lue est refusée.
  for r in
    select k.key src,k.value::int hours,
      (select max(at_utc) from bcr_sync.runs x where x.src=k.key and x.state in ('published','unchanged')) good,
      (select jsonb_build_object('at',x.at_utc,'state',x.state,'reason',left(x.reason,300),'url',left(x.url,300))
        from bcr_sync.runs x where x.src=k.key order by x.at_utc desc,x.id desc limit 1) latest
    from jsonb_each_text(s.sources) k
  loop
    if r.good is null or r.good<moment-make_interval(hours=>r.hours) then
      found:=found||bcr_app.finding('source:'||r.src,'warning',
        'Source illisible : '||case r.src when 'bc' then 'classement Badminton Canada' when 'qc' then 'classement ABC (Québec)'
          when 'ca' then 'calendrier Badminton Canada' when 'ts' then 'tournois à venir' else r.src end,
        'L''app garde les dernières données reçues, mais elles ne se mettent plus à jour.',
        'Vérifie que le site source fonctionne. Si oui, sa page a peut-être changé : transmets ce message à Claude.',
        jsonb_build_array(jsonb_build_array('Dernière lecture acceptée',bcr_app.monitor_time(r.good)),
          jsonb_build_array('Dernier essai',bcr_app.monitor_time((r.latest->>'at')::timestamptz)),
          jsonb_build_array('Résultat',coalesce(r.latest->>'state','aucun')),
          jsonb_build_array('Raison',coalesce(r.latest->>'reason','non précisée')),
          jsonb_build_array('Page',coalesce(r.latest->>'url','inconnue'))));
    end if;
  end loop;

  -- Matchs reçus depuis plus d'une heure mais absents des statistiques.
  select refreshed_at into at from bcr_stats.snapshot_v1 where singleton;
  select count(*) into n from bcr_actif.reception where etat='intégré' and recu>at and recu<moment-interval '1 hour';
  if n>0 then
    found:=found||bcr_app.finding('stats:late','critical','Les cotes et les classements sont en retard',
      'De nouveaux matchs sont reçus mais ne comptent pas encore dans les cotes et les classements.',
      'Transmets ce message à Claude.',
      jsonb_build_array(jsonb_build_array('Matchs en attente',n::text),
        jsonb_build_array('Dernier calcul',bcr_app.monitor_time(at))));
  end if;

  -- Traitements qui abandonnent ou s'acharnent.
  select count(*),min(created_at) into n,at from bcr_app.cleanup_tasks where attempts>=5;
  if n>0 then
    found:=found||bcr_app.finding('cleanup:stuck','warning','Suppression de compte incomplète',
      'Un fichier d''un compte supprimé, ou son abonnement, n''a pas pu être retiré. La personne peut encore être facturée.',
      'Transmets ce message à Claude rapidement.',
      jsonb_build_array(jsonb_build_array('Tâches bloquées',n::text),
        jsonb_build_array('Abonnements concernés',(select count(*) from bcr_app.cleanup_tasks where attempts>=5 and kind='subscription')::text),
        jsonb_build_array('Depuis',bcr_app.monitor_time(at))));
  end if;
  select count(*) into n from bcr_app.media_files where state='uploaded' and process_attempts>=5;
  if n>0 then
    found:=found||bcr_app.finding('media:stuck','warning','Des photos n''ont pas pu être traitées',
      'Ces photos ne peuvent pas être publiées ni vendues.','Transmets ce message à Claude.',
      jsonb_build_array(jsonb_build_array('Photos bloquées',n::text),
        jsonb_build_array('Erreurs',coalesce((select string_agg(distinct left(process_error,120),' ; ')
          from bcr_app.media_files where state='uploaded' and process_attempts>=5),'non précisées'))));
  end if;

  -- Limites des forfaits gratuits.
  n:=pg_database_size(current_database())/1000000;
  if n>=s.database_limit_mb*0.8 then
    found:=found||bcr_app.finding('limit:database',case when n>=s.database_limit_mb*0.95 then 'critical' else 'warning' end,
      'La base de données est presque pleine',
      'À la limite du forfait, la base passe en lecture seule : plus d''inscriptions ni de nouveaux résultats.',
      'Passe au forfait Supabase Pro, ou demande à Claude de libérer de l''espace.',
      jsonb_build_array(jsonb_build_array('Taille',n||' Mo'),jsonb_build_array('Limite du forfait',s.database_limit_mb||' Mo')));
  end if;
  -- Le compteur de Resend repart à minuit UTC. Un compte ne garde que son dernier envoi : c'est un minimum.
  at:=date_trunc('day',moment at time zone 'UTC') at time zone 'UTC';
  select (select count(*) from auth.users where confirmation_sent_at>=at)+(select count(*) from auth.users where recovery_sent_at>=at)
    +(select count(*) from bcr_app.incident_mails where sent_at>=at) into n;
  if n>=s.signup_mail_limit*0.7 then
    found:=found||bcr_app.finding('limit:mail',case when n>=s.signup_mail_limit*0.9 then 'critical' else 'warning' end,
      'Limite de courriels presque atteinte',
      'Une fois la limite atteinte, les nouvelles inscriptions et les mots de passe oubliés sont bloqués jusqu''à minuit UTC (19 h ou 20 h à Montréal).',
      'Passe au forfait Resend Pro aujourd''hui si les inscriptions continuent.',
      jsonb_build_array(jsonb_build_array('Courriels envoyés aujourd''hui (au moins)',n::text),
        jsonb_build_array('Limite par jour',s.signup_mail_limit::text)));
  end if;
  return found;
exception when others then
  -- Un contrôle cassé est lui-même une panne, jamais un silence.
  return found||bcr_app.finding('monitor:check','critical','La surveillance a rencontré une erreur',
    'Certaines pannes peuvent ne pas être détectées.','Transmets ce message à Claude.',
    jsonb_build_array(jsonb_build_array('Message d''erreur',left(sqlerrm,500)),jsonb_build_array('Code',sqlstate)));
end $$;

-- 4. Enregistrement. Une panne garde la même ligne tant qu'elle dure. Si elle revient dans les 30 minutes,
--    la même ligne est rouverte : pas de deuxième courriel. Le courriel « réglée » part donc après 30 minutes.
create function bcr_app.incident_apply(p_scope text,p_findings jsonb) returns void
language plpgsql security definer set search_path=pg_catalog as $$
declare f jsonb; target bigint; moment timestamptz:=clock_timestamp(); event_at timestamptz; known timestamptz; more integer;
begin
  perform pg_advisory_xact_lock(hashtextextended('bcr-incidents',0));
  for f in select * from jsonb_array_elements(p_findings) loop
    event_at:=(f->>'last_event_at')::timestamptz;
    more:=1;
    select incident_id,last_event_at into target,known from bcr_app.incidents
      where key=f->>'key' and (closed_at is null or closed_at>moment-interval '30 minutes')
      order by closed_at desc nulls first limit 1;
    if p_scope='app' then
      -- Les fenêtres de lecture des journaux se chevauchent : seules les erreurs plus récentes comptent.
      if event_at is null then continue; end if;
      if target is null then
        select max(last_event_at) into known from bcr_app.incidents where key=f->>'key';
      end if;
      select count(*) into more from jsonb_array_elements_text(f->'events') e where known is null or e::timestamptz>known;
      if more=0 then continue; end if;
    end if;
    if target is null then
      insert into bcr_app.incidents(key,scope,severity,title,impact,action,details,occurrences,opened_at,last_event_at)
        values(f->>'key',p_scope,f->>'severity',left(f->>'title',200),f->>'impact',f->>'action',f->'details',more,
          coalesce((f->>'first_event_at')::timestamptz,moment),event_at) returning incident_id into target;
      insert into bcr_app.incident_mails(incident_id,phase) values(target,'open');
    else
      update bcr_app.incidents set severity=case when severity='critical' then severity else f->>'severity' end,
        title=left(f->>'title',200),impact=f->>'impact',action=f->>'action',details=f->'details',
        occurrences=occurrences+more,last_seen_at=moment,last_event_at=coalesce(event_at,last_event_at),closed_at=null
        where incident_id=target;
      delete from bcr_app.incident_mails where incident_id=target and phase='close' and sent_at is null;
    end if;
  end loop;
  -- Fermeture : tout de suite pour un contrôle redevenu bon ; après une heure sans nouvelle erreur pour l'app.
  with closed as (
    update bcr_app.incidents i set closed_at=moment where i.scope=p_scope and i.closed_at is null
      and case when p_scope='app' then i.last_seen_at<moment-interval '1 hour'
        else not exists(select from jsonb_array_elements(p_findings) x where x->>'key'=i.key) end
    returning incident_id)
  insert into bcr_app.incident_mails(incident_id,phase,next_at)
    select incident_id,'close',moment+interval '30 minutes' from closed on conflict do nothing;
end $$;

-- 5. Passage. Au plus un toutes les 4 minutes : un appel extérieur à la fonction Edge ne déclenche rien de plus.
create function public.bcr_monitor_begin_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare s bcr_app.monitor_settings; moment timestamptz:=clock_timestamp();
begin
  update bcr_app.monitor_settings set begun_at=moment
    where id and enabled and (begun_at is null or begun_at<moment-interval '4 minutes') returning * into s;
  if not found then return jsonb_build_object('ok',true,'go',false); end if;
  perform bcr_app.incident_apply('base',bcr_app.monitor_findings());
  -- Dix minutes de recouvrement : un journal peut arriver en retard. Après une interruption, une heure au plus.
  return jsonb_build_object('ok',true,'go',true,
    'logs_from',greatest(coalesce(s.logs_until,moment)-interval '10 minutes',moment-interval '1 hour'),'logs_to',moment);
end $$;

create function public.bcr_monitor_report_v1(p_probes jsonb,p_app jsonb,p_logs_state text,p_logs_until timestamptz,p_mail_state text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare s bcr_app.monitor_settings; items jsonb; room integer; moment timestamptz:=clock_timestamp();
begin
  if jsonb_typeof(p_probes) is distinct from 'array' or jsonb_array_length(p_probes)>50
    or (p_app is not null and (jsonb_typeof(p_app)<>'array' or jsonb_array_length(p_app)>50))
  then return bcr_app.auth_error('invalid_input'); end if;
  perform bcr_app.incident_apply('probe',p_probes);
  -- Journaux non lus (p_app nul) : aucune panne de l'app n'est ouverte ni fermée.
  if p_app is not null then perform bcr_app.incident_apply('app',p_app); end if;
  update bcr_app.incidents set closed_at=moment where scope='test' and closed_at is null and opened_at<moment-interval '10 minutes';
  update bcr_app.monitor_settings set reported_at=moment,logs_state=p_logs_state,mail_state=p_mail_state,
    logs_until=coalesce(p_logs_until,logs_until) where id returning * into s;
  if p_mail_state<>'ready' or s.mail_to is null then return jsonb_build_object('ok',true,'mails','[]'::jsonb); end if;
  -- Plafond : les alertes partagent la limite quotidienne d'envoi avec les inscriptions.
  select s.mail_daily_cap-count(*) into room from bcr_app.incident_mails where sent_at>moment-interval '24 hours';
  with due as (
    select m.incident_id,m.phase from bcr_app.incident_mails m
      where m.sent_at is null and m.next_at<=moment and m.attempts<8
        -- Une panne réglée n'est annoncée que si son début l'a été.
        and (m.phase='open' or exists(select from bcr_app.incident_mails o
          where o.incident_id=m.incident_id and o.phase='open' and o.sent_at is not null))
      order by m.next_at limit greatest(0,least(room,5)) for update skip locked
  ), taken as (
    update bcr_app.incident_mails m set attempts=m.attempts+1,next_at=moment+interval '5 minutes'*power(2,m.attempts)
      from due where (m.incident_id,m.phase)=(due.incident_id,due.phase) returning m.incident_id,m.phase
  ) select coalesce(jsonb_agg(to_jsonb(i)||jsonb_build_object('phase',t.phase) order by i.incident_id),'[]') into items
    from taken t join bcr_app.incidents i using(incident_id);
  return jsonb_build_object('ok',true,'to',s.mail_to,'mails',items);
end $$;

create function public.bcr_monitor_mail_v1(p_incident bigint,p_phase text,p_sent boolean,p_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
begin
  update bcr_app.incident_mails set code=p_code,sent_at=case when p_sent then clock_timestamp() end
    where incident_id=p_incident and phase=p_phase and sent_at is null;
  if not p_sent then update bcr_app.monitor_settings set mail_state=p_code where id; end if;
  return jsonb_build_object('ok',true);
end $$;

-- 6. Réveil par pg_cron. Aucune écriture avant l'appel : la fonction Edge ne doit attendre aucun verrou.
create function bcr_app.monitor_wake() returns text
language plpgsql security definer set search_path=pg_catalog as $$
declare s bcr_app.monitor_settings; r extensions.http_response; code text;
begin
  select * into s from bcr_app.monitor_settings where id;
  if not found or not s.enabled then return 'disabled'; end if;
  begin
    perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','55');
    r:=extensions.http_post(s.service_url||'/functions/v1/bcr-monitor','','application/json');
    code:='http_'||r.status;
  exception when others then code:='network_error'; end;
  if code<>'http_200' then
    perform bcr_app.incident_apply('base',bcr_app.monitor_findings()||bcr_app.finding('monitor:edge','critical',
      'Les fonctions serveur ne répondent pas',
      'Les photos, les paiements, le passage vers le site et les courriels d''alerte peuvent être touchés.',
      'Vérifie https://status.supabase.com. Si tout y est normal, transmets ce message à Claude.',
      jsonb_build_array(jsonb_build_array('Réponse',code),jsonb_build_array('Heure',bcr_app.monitor_time(clock_timestamp())))));
  end if;
  update bcr_app.monitor_settings set wake_at=clock_timestamp(),wake_status=code where id;
  return code;
end $$;

-- 7. Site admin.
create function public.bcr_admin_incidents_v1(p_limit integer default 50) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare s bcr_app.monitor_settings; items jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_limit is null or p_limit not between 1 and 100 then return bcr_app.auth_error('invalid_input'); end if;
  select * into s from bcr_app.monitor_settings where id;
  select coalesce(jsonb_agg(jsonb_build_object('id',x.incident_id,'scope',x.scope,'severity',x.severity,'title',x.title,
      'impact',x.impact,'action',x.action,'details',x.details,'occurrences',x.occurrences,'opened_at',x.opened_at,
      'last_seen_at',x.last_seen_at,'closed_at',x.closed_at,
      'mailed_at',(select sent_at from bcr_app.incident_mails m where m.incident_id=x.incident_id and m.phase='open'))
      order by x.closed_at is not null,x.opened_at desc,x.incident_id desc),'[]') into items
    from (select * from bcr_app.incidents order by closed_at is not null,opened_at desc,incident_id desc limit p_limit) x;
  return jsonb_build_object('ok',true,'items',items,
    'open',(select count(*) from bcr_app.incidents where closed_at is null and scope<>'test'),
    'monitor',jsonb_build_object('enabled',s.enabled,'checked_at',s.reported_at,
      'late',s.enabled and coalesce(s.reported_at<clock_timestamp()-interval '15 minutes',true),
      'logs_state',s.logs_state,'mail_state',s.mail_state,'mail_to',s.mail_to));
end $$;

-- Fausse panne, pour vérifier l'écran et le courriel de bout en bout. Au plus une toutes les 10 minutes.
create function public.bcr_admin_incident_test_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare target bigint;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  perform pg_advisory_xact_lock(hashtextextended('bcr-incidents',0));
  if exists(select from bcr_app.incidents where scope='test' and opened_at>clock_timestamp()-interval '10 minutes')
  then return bcr_app.auth_error('rate_limited'); end if;
  update bcr_app.incidents set closed_at=clock_timestamp() where scope='test' and closed_at is null;
  insert into bcr_app.incidents(key,scope,severity,title,impact,action,details)
    values('test:manual','test','warning','Essai : ceci n''est pas une vraie panne','Aucune. L''app fonctionne normalement.',
      'Rien à faire. Si tu lis ce message par courriel, les alertes fonctionnent.',
      jsonb_build_array(jsonb_build_array('Demandé le',bcr_app.monitor_time(clock_timestamp())))) returning incident_id into target;
  insert into bcr_app.incident_mails(incident_id,phase) values(target,'open');
  return jsonb_build_object('ok',true,'id',target);
end $$;

revoke all on function bcr_app.monitor_time(timestamptz),bcr_app.cron_grace(text),
  bcr_app.finding(text,text,text,text,text,jsonb),bcr_app.job_impact(text),bcr_app.monitor_findings(),
  bcr_app.incident_apply(text,jsonb),bcr_app.monitor_wake(),public.bcr_monitor_begin_v1(),
  public.bcr_monitor_report_v1(jsonb,jsonb,text,timestamptz,text),public.bcr_monitor_mail_v1(bigint,text,boolean,text),
  public.bcr_admin_incidents_v1(integer),public.bcr_admin_incident_test_v1() from public,anon,authenticated,service_role;
grant execute on function public.bcr_monitor_begin_v1(),public.bcr_monitor_report_v1(jsonb,jsonb,text,timestamptz,text),
  public.bcr_monitor_mail_v1(bigint,text,boolean,text) to service_role;
grant execute on function public.bcr_admin_incidents_v1(integer),public.bcr_admin_incident_test_v1() to authenticated;

-- Horaire, une fois la fonction Edge déployée. En production, la tâche s'appelle bcr-monitor :
--   select cron.schedule('bcr-staging-monitor','2-59/5 * * * *','select bcr_app.monitor_wake();');
