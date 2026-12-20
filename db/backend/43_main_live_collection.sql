-- 43 • Collecte en direct des tournois principaux (ABC, Badminton Canada, RSEQ universitaire). STAGING SEULEMENT.
-- Demande du propriétaire du 2026-12-20 : l'ABC 4 en cours affichait « Aucun match publié dans BCR ». Le staging n'a
-- ni le calendrier badminton.ca (bcr_sync.current_tournaments est vide) ni la tâche bcr-matchs-ca de la production :
-- aucune journée n'était lue pendant un tournoi. Cette migration lit les journées des seuls tournois principaux
-- (bcr_app.event_circuit non nul, même règle que l'onglet « Principaux ») à partir du calendrier tournamentsoftware déjà
-- tenu à jour sur staging (migration 26, tâche quotidienne de 36).
--
-- Même circuit que le collecteur de la production (bcr_actif.collecter) et que la reprise de l'historique :
-- bcr_actif.publier (observations, réception, intégration), puis bcr_actif.rapprocher pour les identités, sans aucune
-- règle de validation assouplie. Une page à la fois, une page par minute au plus, arrêt 24 h sur 401, 403 ou 429.
-- Différence voulue avec collecter() : une page vide (tableaux pas encore publiés, journée à venir) n'est pas une erreur,
-- sinon la journée s'arrêtait après cinq essais et n'était plus jamais relue.
--
-- Planification (pg_cron, gratuit, déjà activé sur staging par 36) : lecture chaque minute, identités toutes les
-- 5 minutes, statistiques toutes les 15 minutes seulement si un nouveau match a été validé depuis la dernière
-- actualisation. Jamais en production : la production a ses propres tâches bcr-*.

-- Journées à lire : tournois principaux de 8 jours au plus, de la veille - 7 jours au lendemain, non annulés.
create or replace function bcr_actif.principaux_planifier(p_today date)
returns integer language plpgsql
set search_path=pg_catalog,bcr_actif as $$
declare n int;
begin
  insert into journees(tid,j)
  select t.tid,t.starts_on+i
  from (select distinct on (tid) tid,title,organizer,starts_on,ends_on from bcr_sync.tournaments order by tid,batch desc) t
  cross join lateral generate_series(0,least(t.ends_on-t.starts_on,7)) i
  where t.ends_on-t.starts_on between 0 and 7 and t.starts_on+i between p_today-7 and p_today+1
    and t.title !~* 'cancel+ed|annul' and bcr_app.event_circuit(t.title,t.organizer) is not null
  on conflict do nothing;
  get diagnostics n=row_count;
  return n;
end $$;

-- Applique une page lue (sans réseau, testable). Toujours une ligne de journees mise à jour, jamais d'exception.
create or replace function bcr_actif.principaux_appliquer(p_tid uuid, p_j date, p_status integer, p_html text, p_now timestamp)
returns text language plpgsql
set search_path=pg_catalog,bcr_actif as $$
declare z journees; jour date:=p_now::date; hash text; nb int; prochain interval; e text;
begin
  select * into z from journees where tid=p_tid and j=p_j for update;
  if not found then raise exception 'journée inconnue'; end if;
  prochain:=case when p_j=jour and p_now::time between '07:00' and '23:00' then interval '55 seconds'
                 when p_j>jour then interval '1 hour' when p_j=jour then interval '2 hours'
                 when p_j>=jour-1 then interval '12 hours' else interval '10 days' end;
  begin
    if p_status is distinct from 200 or p_html is null then raise exception 'HTTP %',coalesce(p_status::text,'?'); end if;
    if position(lower(p_tid::text) in lower(p_html))=0 then raise exception 'page non confirmée'; end if;
    hash:=md5(p_html);
    if z.empreinte=hash then nb:=z.n;
    elsif position(to_char(p_j,'FMMonth FMDD, YYYY') in p_html)=0 then nb:=0; -- tableaux pas encore publiés
    else nb:=publier(p_tid,p_j,p_html); end if;
    if nb>0 and nb<coalesce(z.n,0)*0.7 then raise exception 'page partielle'; end if;
    update journees set lu=now(),empreinte=hash,n=greatest(nb,coalesce(z.n,0)),
      etat=case when nb=0 then 'vide' else 'ok' end,erreurs=0,
      prochaine=now()+case when nb=0 and p_j<=jour then least(prochain,interval '10 minutes') else prochain end
    where tid=p_tid and j=p_j;
    return p_tid||' '||p_j||' '||nb;
  exception when others then
    get stacked diagnostics e=message_text;
    update journees set lu=now(),etat=left(e,180),erreurs=erreurs+1,
      prochaine=now()+interval '30 minutes'*power(2,erreurs) where tid=p_tid and j=p_j;
    return e;
  end;
end $$;

-- Une page par appel (tâche chaque minute). Même verrou que collecter() et rapprocher().
create or replace function bcr_actif.collecter_principaux()
returns text language plpgsql
set search_path=pg_catalog,bcr_actif,extensions as $$
declare z journees; r extensions.http_response; l timestamp:=now() at time zone 'America/Toronto'; jour date:=l::date;
begin
  if not pg_try_advisory_xact_lock(63982571) then return 'occupé'; end if;
  perform principaux_planifier(jour);
  if exists(select from journees where etat in ('HTTP 429','HTTP 403','HTTP 401') and lu>now()-interval '24 hours') then
    return 'pause source';
  end if;
  select * into z from journees jj where prochaine<=now() and jj.j>=jour-8 and erreurs<5
    and exists(select from bcr_sync.tournaments t where t.tid=jj.tid and bcr_app.event_circuit(t.title,t.organizer) is not null)
  order by prochaine,jj.j desc,tid limit 1 for update skip locked;
  if not found then return 'repos'; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','30');
  begin
    r:=extensions.http_get('https://badmintoncanada.tournamentsoftware.com/tournament/'||z.tid||'/matches/'||to_char(z.j,'YYYYMMDD'));
  exception when others then
    return principaux_appliquer(z.tid,z.j,null,null,l);
  end;
  return principaux_appliquer(z.tid,z.j,r.status,r.content,l);
end $$;

-- Actualisation des statistiques seulement si un match a été validé depuis la précédente.
create or replace function bcr_stats.refresh_if_new_v1()
returns jsonb language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare since timestamptz; n bigint;
begin
  if not pg_try_advisory_xact_lock(63982572) then return jsonb_build_object('busy',true); end if;
  select refreshed_at into since from snapshot_v1 where singleton;
  if since is not null and not exists(select from bcr_actif.reception where etat='intégré' and recu>since) then
    return jsonb_build_object('unchanged',true,'snapshot',since);
  end if;
  n:=refresh_v1();
  return jsonb_build_object('refreshed',true,'matches',n);
end $$;

revoke all on function bcr_actif.principaux_planifier(date),
  bcr_actif.principaux_appliquer(uuid,date,integer,text,timestamp),
  bcr_actif.collecter_principaux(),bcr_stats.refresh_if_new_v1() from public,anon,authenticated;

-- Planification (staging seulement : la garde refuse une base qui a déjà les tâches de la production).
do $$ begin
  if to_regclass('cron.job') is null then raise exception 'pg_cron requis (migration 36)'; end if;
  if exists(select from cron.job where jobname in ('bcr-matchs-ca','bcr-identites')) then
    raise exception 'Base de production : migration réservée au staging';
  end if;
  if not exists(select from cron.job where jobname='bcr-staging-principaux-matchs') then
    perform cron.schedule('bcr-staging-principaux-matchs','* * * * *','select bcr_actif.collecter_principaux();');
  end if;
  if not exists(select from cron.job where jobname='bcr-staging-identites') then
    perform cron.schedule('bcr-staging-identites','*/5 * * * *','select bcr_actif.rapprocher();');
  end if;
  if not exists(select from cron.job where jobname='bcr-staging-stats') then
    perform cron.schedule('bcr-staging-stats','*/15 * * * *','select bcr_stats.refresh_if_new_v1();');
  end if;
end $$;
