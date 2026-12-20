-- 39 • Lectures du site web admin : comptes, journal des actions administrateur, santé de la collecte.
-- Demande du propriétaire (2026-12-20). Trois RPC en lecture seule, réservées à bcr_app.usage_admin() (donc à une
-- session administrateur en 2FA depuis 38). Aucune table, aucune écriture, aucun droit client sur les schémas privés,
-- aucun coût. Les courriels ne sont montrés qu'à l'administrateur, comme les identifiants de compte déjà exposés
-- par les files de l'étape 9.
do $$ begin
  if to_regprocedure('public.bcr_admin_session_v1()') is null
  then raise exception '39 exige 38 (bcr_admin_session_v1)' using errcode='55000'; end if;
  if to_regprocedure('public.bcr_admin_accounts_v1(text,integer,integer)') is not null
  then raise exception '39 est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Comptes : recherche par courriel (fragment) ou identifiant exact ; sans recherche, les plus récents.
create function public.bcr_admin_accounts_v1(p_query text default null,p_limit integer default 25,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog' as $$
declare q text:=nullif(btrim(p_query),''); target uuid; result jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000
    or length(q)>200 or q ~ '[[:cntrl:]]' then return bcr_app.auth_error('invalid_input'); end if;
  if q ~* '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' then target:=q::uuid; end if;
  select coalesce(jsonb_agg(x order by x.created_at desc,x.user_id),'[]') into result from (
    select u.id user_id,u.email,b.created_at,u.last_sign_in_at,u.email_confirmed_at is not null confirmed,
      a.locale,a.age_band,a.blocked_at suspended_at,
      exists(select from bcr_app.user_roles r where r.user_id=u.id and r.role='admin') is_admin,
      exists(select from auth.mfa_factors f where f.user_id=u.id and f.status='verified') mfa,
      coalesce((select jsonb_agg(r.role order by r.role) from bcr_app.user_roles r where r.user_id=u.id),'[]') roles,
      coalesce((select jsonb_agg(jsonb_build_object('id_bcr',l.id_bcr,'name',g.nom,'status',l.status) order by l.id_bcr)
        from bcr_app.current_links l join bcr_actif.registre g using(id_bcr) where l.user_id=u.id),'[]') profiles
    from bcr_app.users b join auth.users u on u.id=b.user_id
    left join bcr_app.account_settings a on a.user_id=b.user_id
    where q is null or u.id=target
      or (target is null and strpos(lower(u.email),lower(q))>0)
    order by b.created_at desc,b.user_id limit p_limit offset p_offset) x;
  return jsonb_build_object('ok',true,'items',result);
end $$;

-- 2. Journal des actions administrateur, toutes sources confondues, du plus récent au plus ancien.
--    Curseur : p_before (horodatage exclu). Les décisions qui ne gardent que la dernière valeur (tableaux, tournois
--    pour la cote, sexe) apparaissent à la date de cette dernière décision.
create function public.bcr_admin_activity_v1(p_limit integer default 50,p_before timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog' as $$
declare result jsonb; cutoff timestamptz:=coalesce(p_before,'infinity'::timestamptz);
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if p_limit is null or p_limit not between 1 and 100 then return bcr_app.auth_error('invalid_input'); end if;
  with e(at,actor,area,action,target,label) as (
    select l.at,l.actor,'announcement',l.action,l.announcement_id::text,l.snapshot->>'title_fr'
      from bcr_app.announcement_log l where l.at<cutoff
    union all
    select h.at,h.actor_id,'highlight',h.action,h.clip_id::text,null
      from bcr_app.highlight_log h where h.actor_role='admin' and h.at<cutoff
    union all
    select p.decided_at,p.reviewer,'profile',p.decision,c.id_bcr,g.nom
      from bcr_app.profile_reviews p join bcr_app.player_claims c using(claim_id)
      left join bcr_actif.registre g on g.id_bcr=c.id_bcr where p.decided_at<cutoff
    union all
    select s.decided_at,s.decided_by,'account',s.action,s.user_id::text,null
      from bcr_app.account_suspensions s where s.decided_at<cutoff
    union all
    select r.decided_at,r.decided_by,'match_report',r.status,r.rencontre,g.nom
      from bcr_app.match_reports r left join bcr_actif.registre g on g.id_bcr=r.id_bcr
      where r.decided_by is not null and r.decided_at<cutoff
    union all
    select t.decided_at,t.decided_by,'takedown',t.status,t.media_id::text,g.nom
      from bcr_app.media_takedowns t left join bcr_actif.registre g on g.id_bcr=t.id_bcr
      where t.decided_by is not null and t.decided_at<cutoff
    union all
    select v.decided_at,v.decided_by,'rating_event',case when v.included then 'include' else 'exclude' end,
      v.event_id::text,(select title from bcr_app.events x where x.event_id=v.event_id)
      from bcr_app.rating_events v where v.decided_by is not null and v.decided_at<cutoff
    union all
    select k.decided_at,k.decided_by,'ranking_gender',k.gender,k.id_bcr,g.nom
      from bcr_app.ranking_genders k left join bcr_actif.registre g on g.id_bcr=k.id_bcr
      where k.decided_by is not null and k.decided_at<cutoff
    union all
    select d.decided_at,d.decided_by,'discipline',d.kind,d.label,d.label
      from bcr_app.discipline_labels d where d.decided_by is not null and d.decided_at<cutoff
  )
  select coalesce(jsonb_agg(jsonb_build_object('at',x.at,'area',x.area,'action',x.action,'target',x.target,
      'label',x.label,'actor',x.actor,'actor_email',(select email from auth.users u where u.id=x.actor))
      order by x.at desc,x.area,x.target),'[]') into result
  from (select * from e order by at desc,area,target limit p_limit) x;
  return jsonb_build_object('ok',true,'items',result,
    'next',case when jsonb_array_length(result)=p_limit then result->(p_limit-1)->'at' end);
end $$;

-- 3. Santé de la collecte : tâches planifiées, dernières lectures par source, journées de tournoi,
--    classement national et dernière actualisation des statistiques. Lecture seule, bornée.
create function public.bcr_admin_collection_health_v1() returns jsonb
language plpgsql stable security definer set search_path to 'pg_catalog' as $$
declare jobs jsonb:='[]'; sources jsonb; days jsonb; nat jsonb; stats jsonb; rankings jsonb;
begin
  if not bcr_app.usage_admin() then return bcr_app.auth_error('role_denied'); end if;
  if to_regclass('cron.job') is not null then
    execute $q$select coalesce(jsonb_agg(jsonb_build_object('name',j.jobname,'schedule',j.schedule,'active',j.active,
        'runs',(select coalesce(jsonb_agg(jsonb_build_object('at',d.start_time,'status',d.status,
            'message',left(d.return_message,200)) order by d.start_time desc),'[]')
          from (select * from cron.job_run_details r where r.jobid=j.jobid order by r.start_time desc limit 5) d))
        order by j.jobname),'[]')
      from cron.job j where j.jobname like 'bcr-%'$q$ into jobs;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('src',s.src,'last_at',s.at_utc,'last_state',s.state,'last_reason',left(s.reason,200),
      'last_n',s.n,'last_published',(select max(at_utc) from bcr_sync.runs p where p.src=s.src and p.state='published'),
      'failures_7d',(select count(*) from bcr_sync.runs f where f.src=s.src and f.state='rejected'
        and f.at_utc>clock_timestamp()-interval '7 days')) order by s.src),'[]') into sources
    from (select distinct on (src) * from bcr_sync.runs order by src,at_utc desc,id desc) s;
  select jsonb_build_object('total',count(*),
      'by_state',coalesce((select jsonb_object_agg(etat,n) from (select etat,count(*) n from bcr_actif.journees group by etat) z),'{}'),
      'with_errors',count(*) filter(where erreurs>0),
      'overdue',count(*) filter(where prochaine is not null and prochaine<clock_timestamp()-interval '1 hour'),
      'last_read',max(lu)) into days
    from bcr_actif.journees;
  select jsonb_build_object('edition',n.edition,'week',n.week,'entries',n.c,'read_at',r.at_utc) into nat
    from (select batch,edition,week,count(*) c from bcr_sync.national group by batch,edition,week
      order by batch desc limit 1) n left join bcr_sync.runs r on r.id=n.batch;
  select jsonb_build_object('refreshed_at',refreshed_at,'matches',matches) into stats from bcr_stats.snapshot_v1 limit 1;
  select jsonb_build_object('as_of',as_of,'compared_to',compared_to) into rankings from bcr_stats.rankings_state_v1 limit 1;
  return jsonb_build_object('ok',true,'checked_at',clock_timestamp(),'jobs',jobs,'sources',sources,'days',days,
    'national',nat,'stats',stats,'rankings',rankings);
end $$;

revoke all on function public.bcr_admin_accounts_v1(text,integer,integer),public.bcr_admin_activity_v1(integer,timestamptz),
  public.bcr_admin_collection_health_v1() from public,anon,authenticated,service_role;
grant execute on function public.bcr_admin_accounts_v1(text,integer,integer),public.bcr_admin_activity_v1(integer,timestamptz),
  public.bcr_admin_collection_health_v1() to authenticated;
