-- BCR • Reprise de l'historique tournamentsoftware (staging). Installation unique, après 18.
-- Demande du propriétaire (2026-12-15) : remplir le classement BCR avec les vrais matchs depuis le 1er septembre 2025,
-- tournois de Badminton Canada (canadiens), Badminton Québec (ABC) et RSEQ seulement. Le propriétaire a l'autorisation
-- de tournamentsoftware pour la lecture automatisée. Lecture lente : une page à la fois, une seconde de pause,
-- arrêt complet sur 401, 403 ou 429. Les matchs passent par le circuit existant (publier, reception, integrer),
-- aucune règle de validation n'est assouplie. Fichier non numéroté : le numéro 19 est réservé à l'étape 12.
do $$ begin
  if to_regclass('bcr_sync.national') is null then raise exception 'La migration 18 doit être installée avant la reprise' using errcode='55000'; end if;
  if to_regclass('bcr_sync.history_queue') is not null
  then raise exception 'La reprise est déjà installée' using errcode='55000'; end if;
end $$;

-- 1. Source « ts » : les tournois découverts par la recherche tournamentsoftware forment leur propre lot.
alter table bcr_sync.runs drop constraint runs_src_check,
  add constraint runs_src_check check(src in ('ca','qc','bc','ts'));

-- 2. Tournois internationaux : l'organisateur affiché « Badminton Canada International » couvre surtout des tournois
-- à l'étranger (Hong Kong Open, Irish Open…). Seuls ceux qui se jouent au Canada comptent (titre « Canada » ou « Canadian »).
create or replace function bcr_app.rating_body_rule(title text,organizer text) returns text
language sql stable set search_path=pg_catalog as $$
  select case
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton canada international\M'
      then case when bcr_sync.norm(coalesce(title,''))~'\mcanad' then 'canada' end
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton canada\M' then 'canada'
    when bcr_sync.norm(coalesce(organizer,''))~'\mbadminton quebec\M'
      or bcr_sync.norm(coalesce(title,''))~'\mabc\M' then 'quebec'
    when bcr_sync.norm(coalesce(organizer,'')||' '||coalesce(title,''))~'\mrseq\M' then 'rseq'
  end
$$;

-- 3. File de travail. search : la recherche sur une plage de dates (month = premier jour, page = nombre de jours) ;
-- le site renvoie au plus 50 tournois par recherche, donc des plages d'une semaine, redécoupées par jour si pleines ; index : la page Matches d'un tournoi reconnu
-- (liste des journées) ; day : une journée de matchs.
create table bcr_sync.history_queue(
  id bigint generated always as identity primary key,
  run bigint not null references bcr_sync.runs,
  kind text not null check(kind in ('search','index','day')),
  month date, page int, tid uuid, day date,
  state text not null default 'todo' check(state in ('todo','done','failed')),
  tries int not null default 0, n int, reason text, read_at timestamptz,
  unique nulls not distinct (kind,month,page,tid,day),
  check((kind='search' and month is not null and page between 1 and 31 and tid is null and day is null)
     or (kind='index' and tid is not null and month is null and day is null)
     or (kind='day' and tid is not null and day is not null and month is null))
);
create index history_todo on bcr_sync.history_queue(id) where state='todo';
alter table bcr_sync.history_queue enable row level security;
revoke all on bcr_sync.history_queue from public,anon,authenticated;

-- 4. Lecteurs purs (testés sans réseau).
create function bcr_sync.history_search_items(html text)
returns table(tid uuid,title text,organizer text,city text,starts_on date,ends_on date,date_raw text)
language sql immutable set search_path=pg_catalog as $$
  with b as (select x from regexp_split_to_table(html,'class="media__wrapper"') with ordinality s(x,i) where i>1),
  f as (select substring(x from '(?i)/sport/tournament\?id=([0-9a-f-]{36})') id,
               substring(x from 'title="([^"]+)"[[:space:]]+class="media__link"') t,
               regexp_replace(substring(x from 'icon-marker.*?nav-link__value">([^<]+)<'),'[[:space:]]+',' ','g') s,
               array(select m[1] from regexp_matches(x,'<time datetime="([0-9]{4}-[0-9]{2}-[0-9]{2})','g') m) d
        from b)
  select id::uuid, bcr_sync.clean(t), nullif(bcr_sync.clean(split_part(s,' | ',1)),''),
         nullif(bcr_sync.clean(substr(s,length(split_part(s,' | ',1))+4)),''),
         d[1]::date, coalesce(d[2],d[1])::date, array_to_string(d,' to ')
  from f where id is not null and t is not null and cardinality(d) between 1 and 2 and coalesce(d[2],d[1])>=d[1]
$$;

create function bcr_sync.history_days(html text,p_tid uuid) returns setof date
language sql immutable set search_path=pg_catalog as $$
  select distinct to_date(m[1],'YYYYMMDD')
  from regexp_matches(html,'(?i)/tournament/'||p_tid::text||'/matches/([0-9]{8})','g') m order by 1
$$;

-- 5. Application d'une page lue (séparée de la lecture pour les tests). Renvoie le nombre d'éléments trouvés.
create function bcr_sync.history_apply(p_item bigint,p_status int,html text) returns int
language plpgsql set search_path=pg_catalog,bcr_sync as $$
declare q history_queue; nr int:=0; t record; d date; first_day date; last_day date; today date:=(now() at time zone 'America/Montreal')::date;
begin
  select * into q from history_queue where id=p_item for update;
  if not found then raise exception 'élément inconnu'; end if;
  if p_status is distinct from 200 or html is null then raise exception 'HTTP %',p_status; end if;
  if q.kind='search' then
    for t in select * from history_search_items(html) loop
      insert into tournaments(batch,tid,title,organizer,city,date_raw,starts_on,ends_on,search_key)
      values(q.run,t.tid,t.title,t.organizer,t.city,t.date_raw,t.starts_on,t.ends_on,norm(concat_ws(' ',t.title,t.organizer,t.city)))
      on conflict do nothing;
      nr:=nr+1;
      if (select included from bcr_app.rating_event_v2(t.tid)) and t.ends_on>=date '2025-09-01' and t.starts_on<=today
         and t.title !~* 'cancel+ed|annul' then
        insert into history_queue(run,kind,tid) values(q.run,'index',t.tid) on conflict do nothing;
      end if;
    end loop;
    -- Au plus 50 résultats par recherche : une plage pleine est redécoupée jour par jour.
    if nr>=50 and q.page>1 then
      insert into history_queue(run,kind,month,page)
      select q.run,'search',g::date,1 from generate_series(q.month,q.month+q.page-1,interval '1 day') g on conflict do nothing;
    elsif nr>=50 then
      update history_queue set reason='plafond de 50 résultats atteint sur une journée' where id=p_item;
    end if;
  elsif q.kind='index' then
    if position(lower(q.tid::text) in lower(html))=0 then raise exception 'tournoi non confirmé'; end if;
    select min(starts_on),max(ends_on) into first_day,last_day from tournaments where tid=q.tid and batch=q.run;
    for d in select x from history_days(html,q.tid) x loop
      if d between greatest(first_day,date '2025-09-01') and least(last_day,today) then
        insert into history_queue(run,kind,tid,day) values(q.run,'day',q.tid,d) on conflict do nothing;
        nr:=nr+1;
      end if;
    end loop;
  else
    if position(lower(q.tid::text) in lower(html))=0 or position(to_char(q.day,'FMMonth FMDD, YYYY') in html)=0
    then raise exception 'page ou date non confirmée'; end if;
    -- Même circuit que le collecteur en direct : observations, puis réception seulement si les identités sont connues.
    nr:=bcr_actif.publier(q.tid,q.day,html);
    insert into bcr_actif.journees(tid,j,prochaine,lu,etat,empreinte,n,erreurs)
    values(q.tid,q.day,'infinity',now(),'ok',md5(html),nr,0)
    on conflict(tid,j) do update set lu=excluded.lu,etat='ok',empreinte=excluded.empreinte,n=excluded.n,erreurs=0;
  end if;
  update history_queue set state='done',n=nr,read_at=now(),tries=tries+1,
    reason=case when reason like 'plafond%' then reason end where id=p_item;
  return nr;
end $$;

-- 6. Démarrage : un lot « ts » et une recherche par semaine. La recherche commence un mois plus tôt que les matchs
-- (1er août 2025) pour trouver les ligues commencées avant septembre ; seules les journées depuis le 1er septembre sont lues.
create function bcr_sync.history_start(p_from date default date '2025-08-01',p_to date default null) returns bigint
language plpgsql set search_path=pg_catalog,bcr_sync as $$
declare rid bigint; m date; last_d date:=coalesce(p_to,(now() at time zone 'America/Montreal')::date);
begin
  if exists(select from history_queue where state='todo') then raise exception 'Une reprise est déjà en cours'; end if;
  if p_from is null or p_from<date '2015-01-01' or p_from>last_d then raise exception 'période invalide'; end if;
  insert into runs(src,url,state) values('ts','https://badmintoncanada.tournamentsoftware.com/find/tournament','pending') returning id into rid;
  for m in select generate_series(p_from,last_d,interval '7 days')::date loop
    insert into history_queue(run,kind,month,page) values(rid,'search',m,least(7,last_d-m+1));
  end loop;
  return rid;
end $$;

-- 7. Une étape : au plus p_max pages, une seconde de pause entre deux lectures. À relancer jusqu'à « terminé ».
create function bcr_sync.history_step(p_max int default 20) returns jsonb
language plpgsql set search_path=pg_catalog,bcr_sync,extensions as $$
declare q history_queue; r extensions.http_response; url text; body text; read int:=0; done int:=0; failed int:=0; e text; stop text;
begin
  if p_max not between 1 and 60 then raise exception 'p_max entre 1 et 60'; end if;
  if not pg_try_advisory_xact_lock(63982573) then return jsonb_build_object('busy',true); end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','45');
  while read<p_max loop
    select * into q from history_queue where state='todo' and tries<3 order by case kind when 'search' then 0 when 'index' then 1 else 2 end,id limit 1;
    exit when not found;
    if read>0 then perform pg_sleep(1); end if;
    read:=read+1;
    begin
      if q.kind='search' then
        url:='https://badmintoncanada.tournamentsoftware.com/find/tournament/DoSearch';
        -- Page=3 : le site renvoie les pages cumulées, plafonnées à 50 résultats.
        body:=format('Page=3&TournamentExtendedFilter.SportID=2&TournamentFilter.DateFilterType=0&TournamentFilter.StartDate=%s&TournamentFilter.EndDate=%s&TournamentFilter.Q=&TournamentExtendedFilter.StatusFilterID=false',
                     to_char(q.month,'YYYY-MM-DD'),to_char(q.month+q.page-1,'YYYY-MM-DD'));
        r:=extensions.http(('POST',url,array[extensions.http_header('X-Requested-With','XMLHttpRequest')],'application/x-www-form-urlencoded',body)::extensions.http_request);
      elsif q.kind='index' then
        r:=extensions.http_get('https://badmintoncanada.tournamentsoftware.com/tournament/'||q.tid||'/Matches');
      else
        r:=extensions.http_get('https://badmintoncanada.tournamentsoftware.com/tournament/'||q.tid||'/matches/'||to_char(q.day,'YYYYMMDD'));
      end if;
      if r.status in (401,403,429) then stop:='HTTP '||r.status; end if;
      exit when stop is not null;
      perform history_apply(q.id,r.status,r.content);
      done:=done+1;
    exception when others then
      get stacked diagnostics e=message_text;
      update history_queue set tries=tries+1,reason=left(e,180),read_at=now(),state=case when tries+1>=3 then 'failed' else 'todo' end where id=q.id;
      failed:=failed+1;
    end;
  end loop;
  if stop is not null then
    update history_queue set reason='arrêt : '||stop,read_at=now() where id=q.id;
    return jsonb_build_object('stopped',stop,'read',read,'done',done,'failed',failed);
  end if;
  if not exists(select from history_queue where state='todo' and tries<3) then
    update runs set state='published',version_id=id,n=(select count(*) from tournaments t where t.batch=runs.id)
    where src='ts' and state='pending';
  end if;
  return jsonb_build_object('read',read,'done',done,'failed',failed,
    'todo',(select count(*) from history_queue where state='todo' and tries<3),
    'finished',not exists(select from history_queue where state='todo' and tries<3));
end $$;

-- 8. Rapprochement des identités sur toute la période (le rapprocher() en direct ne regarde que 14 jours).
-- Mêmes règles strictes : numéro de membre et nom cohérents partout, jamais le nom seul, homonymes et conflits mis de côté.
create function bcr_actif.rapprocher_historique(p_since date default date '2025-09-01') returns jsonb
language plpgsql set search_path=pg_catalog,bcr_actif as $$
declare m record; p record; u text; ids jsonb; e text; created int:=0; n int:=0; k int; rejected int:=0;
begin
  if not pg_try_advisory_xact_lock(63982571) then return jsonb_build_object('busy',true); end if;
  drop table if exists pg_temp.bcr_hist_cand, pg_temp.bcr_hist_choices;
  -- Les étiquettes de statut ajoutées au nom par le site ([Q] qualifié, [WC], [PFR]…) ne font pas partie du nom :
  -- elles sont retirées comme les numéros de tête de série, sinon un même numéro paraît porter deux noms.
  create temporary table bcr_hist_cand on commit drop as
    select tid,j,ref,version,i,num,btrim(regexp_replace(nom,'( *\[[^]]*\])+$','')) nom,
           nom_cle(regexp_replace(nom,'( *\[[^]]*\])+$','')) cle
    from candidats where j>=p_since;
  create index on bcr_hist_cand(tid,j,ref,version);
  analyze bcr_hist_cand;
  -- Estimations faussées par la vue : sans boucles imbriquées, le choix passe de 41 s à quelques secondes.
  set local enable_nestloop=off;
  create temporary table bcr_hist_choices on commit drop as
  with c as materialized (select * from bcr_hist_cand), r as materialized (select cle_interne,id_bcr,nom_cle(nom) cle from registre),
  ab as materialized (select member_no,nom_cle(split_part(full_name,',',2)||' '||split_part(full_name,',',1)) cle from bcr_sync.current_abc where full_name like '%,%'),
  -- Mêmes conditions que rapprocher(), écrites en anti-jointures (une condition par égalité) pour le volume d'une saison.
  -- Numéro de membre provincial (QC12081, ON41828…) ou autre identifiant (club, école, international). Un même nom
  -- porté par un numéro provincial et par un identifiant local (SHA1, BDB10…) n'est pas un homonyme : le numéro
  -- provincial est retenu, l'identifiant local est mis de côté. Deux numéros provinciaux pour un même nom restent
  -- des homonymes, jamais rapprochés.
  k as materialized (select distinct num,cle,num ~ '^(AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$' off from c),
  bad_num as (select num from k group by num having count(distinct cle)>1),
  bad_cle as (select cle,off from k group by cle,off having count(distinct num)>1),
  official as materialized (select cle from k where off union select cle from r where cle_interne ~ '^member[|](AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$'
    union select cle from ab)
  select x.num,x.cle,min(x.nom) nom from c x join k on k.num=x.num and k.cle=x.cle
  where x.num ~ '^[A-Z]{2,3}[0-9]{1,12}$' and length(x.cle)>=4 and x.nom like '% %' and x.nom !~ '[<>#]'
    and not exists(select from bad_num z where z.num=x.num) and not exists(select from bad_cle z where z.cle=x.cle and z.off=k.off)
    and (k.off or not exists(select from official o where o.cle=x.cle))
    and not exists(select from r where r.cle=x.cle and r.cle_interne<>'member|'||x.num
                   and (not k.off or r.cle_interne ~ '^member[|](AB|BC|MB|NB|NL|NS|NT|NU|ON|PE|QC|SK|YT)[0-9]{3,10}$'))
    and not exists(select from r where r.cle_interne='member|'||x.num and r.cle<>x.cle)
    and not exists(select from ab where ab.member_no=x.num and ab.cle<>x.cle)
    and not exists(select from ab where ab.cle=x.cle and ab.member_no<>x.num)
  group by x.num,x.cle;
  create index on bcr_hist_choices(num,cle);
  analyze bcr_hist_choices;
  set local enable_nestloop=on;
  for m in select o.* from observations o where o.etat='identités à rapprocher' and o.j>=p_since
      and not exists(select from observations b where b.tid=o.tid and b.j=o.j and b.ref=o.ref and b.version<>o.version)
      and not exists(select from participations a where a.tournoi=o.tid and a.jour=o.j and a.rencontre like 'lot1-%')
      order by o.j,o.tid,o.ref loop
    ids:='[]'; k:=0;
    begin
      for p in select c.num,t.nom from bcr_hist_cand c join bcr_hist_choices t using(num,cle)
          where c.tid=m.tid and c.j=m.j and c.ref=m.ref and c.version=m.version order by c.i loop
        select id_bcr into u from registre where cle_interne='member|'||p.num;
        if u is null then insert into registre(nom,cle_interne) values(p.nom,'member|'||p.num) returning id_bcr into u; k:=k+1; end if;
        ids:=ids||jsonb_build_array(u);
      end loop;
      if jsonb_array_length(ids)<>jsonb_array_length(m.detail->'membres') then raise exception using errcode='BCR01'; end if;
      insert into reception(source,tournoi,jour,ref,discipline,joueurs,manches)
      values('Tournamentsoftware',m.tid,m.j,m.ref,m.detail->>'tableau',ids,m.detail->'score') returning etat into e;
      if e not in ('intégré','doublon') then raise exception using errcode='BCR01'; end if;
      update observations set etat=e where tid=m.tid and j=m.j and ref=m.ref and version=m.version;
      created:=created+k; n:=n+1;
    exception when sqlstate 'BCR01' then rejected:=rejected+1;
    end;
  end loop;
  return jsonb_build_object('profils',created,'traites',n,'en_attente',rejected);
end $$;

-- 9. Bilan lisible et purge (pour rendre le staging vide aux suites de tests).
create function bcr_sync.history_report() returns jsonb
language sql stable set search_path=pg_catalog,bcr_sync as $$
  select jsonb_build_object(
    'queue',(select jsonb_object_agg(kind||':'||state,c) from (select kind,state,count(*) c from history_queue group by 1,2) x),
    'tournaments',(select count(distinct tid) from tournaments t join runs r on r.id=t.batch where r.src='ts'),
    'recognized',(select count(*) from history_queue where kind='index'),
    'observations',(select jsonb_object_agg(etat,c) from (select etat,count(*) c from bcr_actif.observations group by 1) x),
    'profiles',(select count(*) from bcr_actif.registre),
    'results',(select count(*) from bcr_actif.resultats))
$$;

create function bcr_sync.history_purge() returns jsonb
language plpgsql set search_path=pg_catalog,bcr_sync as $$
declare res jsonb:=bcr_sync.history_report();
begin
  if exists(select from bcr_app.users) or exists(select from auth.users) then raise exception 'Purge refusée : des comptes existent'; end if;
  if exists(select from bcr_actif.participations where rencontre not like 'off-%') then raise exception 'Purge refusée : historique lot1 présent'; end if;
  delete from bcr_actif.participations; delete from bcr_actif.resultats; delete from bcr_actif.reception;
  delete from bcr_actif.observations; delete from bcr_actif.journees;
  delete from bcr_app.discipline_labels; delete from bcr_app.ranking_genders; delete from bcr_app.rating_events;
  delete from history_queue;
  delete from tournaments where batch in (select id from runs where src in ('ts','ca'));
  delete from abc where batch in (select id from runs where src='qc');
  delete from runs where src in ('ts','ca','qc');
  perform bcr_stats.refresh_v1();
  delete from bcr_actif.registre;
  return res;
end $$;

revoke all on function bcr_sync.history_search_items(text), bcr_sync.history_days(text,uuid), bcr_sync.history_apply(bigint,int,text),
  bcr_sync.history_start(date,date), bcr_sync.history_step(int), bcr_actif.rapprocher_historique(date),
  bcr_sync.history_report(), bcr_sync.history_purge() from public,anon,authenticated;
