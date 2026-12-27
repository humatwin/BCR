-- Suite 63, en une transaction annulée : mêmes réponses que la recherche de 25, tenue à jour, droits.
begin;
set local statement_timeout='100s';
create temporary table failures(n serial,label text);
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then insert into pg_temp.failures(label) values(label); end if; end $$;
-- Recherche de référence : indice calculé à la demande par player_prominence (25).
create function pg_temp.old(q text,lim int,off int) returns jsonb language sql as $$
  with w as (select array(select x from regexp_split_to_table(bcr_sync.norm(q),' ') x where x<>'' limit 6) words),
  hits as (select id_bcr,nom as name,case when cle_interne like 'amateur|%' then 'amateur' else 'competition' end kind,
      bcr_sync.norm(nom)=array_to_string(words,' ') exact,starts_with(bcr_sync.norm(nom),array_to_string(words,' ')) first
    from bcr_app.directory d,w where not exists(select from unnest(words) x where position(' '||x in ' '||bcr_sync.norm(d.nom))=0)),
  ranked as (select h.*,p.score,p.best_rating,p.best_pool,p.tournaments
    from hits h cross join lateral bcr_app.player_prominence(h.id_bcr,(statement_timestamp() at time zone 'America/Toronto')::date-365) p
    order by h.exact desc,p.score desc nulls last,h.first desc,lower(h.name),h.id_bcr limit lim offset off)
  select jsonb_build_object('ok',true,'items',coalesce(jsonb_agg(jsonb_build_object('id_bcr',id_bcr,'name',name,'kind',kind,
      'best_rating',round(best_rating::numeric,1),'best_pool',best_pool,'tournaments',tournaments)
    order by exact desc,score desc nulls last,first desc,lower(name),id_bcr),'[]')) from ranked $$;
update bcr_app.search_scores_state set stats_at=null;
select pg_temp.check_ok(bcr_app.search_scores_refresh()='refreshed' and bcr_app.search_scores_refresh()='unchanged','refait une seule fois');
select pg_temp.check_ok(public.bcr_find_profiles_v1(q,lim,off)=pg_temp.old(q,lim,off),'même réponse : '||q||' '||lim||' '||off)
  from unnest(array['li','ma','chen','jean nicolas','a l','Zhang','tremblay','é l','wong','xyrandel']) q,(values(5,0),(50,0),(20,20)) x(lim,off);
-- Tous les joueurs, pas seulement les premiers.
select pg_temp.check_ok(not exists(select from bcr_app.directory d
  cross join lateral bcr_app.player_prominence(d.id_bcr,(statement_timestamp() at time zone 'America/Toronto')::date-365) p
  left join bcr_app.search_scores s using(id_bcr)
  where (p.score,p.best_rating,p.best_pool,p.tournaments) is distinct from (s.score,s.best_rating,s.best_pool,coalesce(s.tournaments,0))),'indice égal pour chaque fiche');
-- Nouveau jour, nouvelles statistiques, ligne périmée ou fausse.
insert into bcr_app.search_scores values('BCR-essai-63',1,1,'MS',1);
update bcr_app.search_scores set tournaments=999 where id_bcr=(select min(id_bcr) from bcr_app.search_scores where id_bcr<>'BCR-essai-63');
update bcr_app.search_scores_state set day=day-1;
select pg_temp.check_ok(bcr_app.search_scores_refresh()='refreshed','nouveau jour : refait');
select pg_temp.check_ok(not exists(select from bcr_app.search_scores where tournaments=999 or id_bcr='BCR-essai-63'),'nouveau jour : lignes corrigées');
update bcr_stats.snapshot_v1 set refreshed_at=refreshed_at+interval '1 second' where singleton;
select pg_temp.check_ok(bcr_app.search_scores_refresh()='refreshed','nouvelles statistiques : refait');
-- Fiche plus récente que le calcul.
insert into bcr_actif.registre(nom,cle_interne) values('Zébulon Xyrandel63','member|QC99990063');
select pg_temp.check_ok((public.bcr_find_profiles_v1('xyrandel63',5,0)->'items'->0->>'tournaments')='0','nouvelle fiche trouvée aussitôt');
select pg_temp.check_ok(public.bcr_find_profiles_v1('a',5,0)->>'code'='invalid_input' and public.bcr_find_profiles_v1('--',5,0)->>'code'='invalid_input','recherches refusées');
-- Droits et horaires.
select pg_temp.check_ok(not has_table_privilege(r,'bcr_app.search_scores','select') and not has_table_privilege(r,'bcr_app.search_scores_state','select')
  and not has_function_privilege(r,'bcr_app.search_scores_refresh()','execute'),'fermé à '||r) from unnest(array['anon','authenticated','service_role']) r;
select pg_temp.check_ok(has_function_privilege(r,'public.bcr_find_profiles_v1(text,integer,integer)','execute'),'recherche ouverte à '||r) from unnest(array['anon','authenticated']) r;
select pg_temp.check_ok(bcr_app.cron_grace(s)=g,'délai '||s) from (values('* * * * *',interval '15 minutes'),('*/5 * * * *','20 minutes'),('2-59/5 * * * *','20 minutes'),
  ('4-59/15 * * * *','60 minutes'),('37 8 * * *','26 hours'),('10 4,10,16,22 * * *','26 hours'),('0 10 * * 3','8 days')) x(s,g);
-- Ménage : le texte exact de la tâche, sur des exécutions fictives.
insert into cron.job_run_details(jobid,runid,job_pid,database,username,command,status,return_message,start_time,end_time)
  select j.jobid,900000000+n,1,'postgres','postgres','essai-63',s,'',now()-a,now()-a from (values(1,'succeeded',interval '3 days',true),(2,'failed','3 days',true),
    (3,'succeeded','1 day',true),(4,'succeeded','3 days',false),(5,'failed','61 days',true)) v(n,s,a,frequent)
  join lateral (select jobid from cron.job where (schedule='* * * * *')=v.frequent and (v.frequent or schedule ~ '^[0-9]+ [0-9]') order by jobid limit 1) j on true;
do $$ begin execute (select command from cron.job where jobname in ('bcr-menage','bcr-staging-menage')); end $$;
select pg_temp.check_ok(array(select runid-900000000 from cron.job_run_details where command='essai-63' order by 1)=array[2,3,4]::bigint[],'ménage : échecs récents et tâches rares gardés');
do $$ declare f text; begin
  select string_agg(label,' | ' order by n) into f from pg_temp.failures;
  if f is not null then raise exception 'bcr_search_light_63 ÉCHEC : %',f; end if;
end $$;
select 'bcr_search_light_63 = OK' as result;
rollback;
