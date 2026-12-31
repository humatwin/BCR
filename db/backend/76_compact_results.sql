-- 76 • Les vieux tournois quittent les tables lourdes : l'archive les porte seule. Une transaction après 75.
-- Demande de JN (2026-12-31) : stockage compact, sans perdre d'information, sans frais.
-- Un match du circuit actuel occupe environ 6 500 octets (observations, reception, resultats, participations et leurs
-- index) en plus de ses places. Une fois le tournoi terminé depuis 60 jours et relu par l'archive, ces copies ne servent plus.
--
--  1. compact(n) : au plus n tournois par passage. Refuse un tournoi au moindre doute (raison dans compacted) :
--     tout résultat intégré doit être dans l'archive avec le même jour, tableau, score, gagnant et les mêmes fiches ; tout
--     autre match vu doit y être aussi (même référence, ou mêmes joueurs le même jour dans le même tableau). Seules les
--     cases d'horaire jamais jouées sont oubliées. Le premier import (lot1) et les photos liées ne sont pas touchés.
--  2. Les lectures qui montraient un match non publié ou son tour lisent l'archive quand l'observation n'est plus là.
--  3. Une photo peut encore être reliée à un vieux match : sa participation est recréée au besoin.
--  4. Tâches : lecture hebdomadaire des tournois terminés, toutes provinces et tous organisateurs, et compactage de nuit.
-- Retrait : db/rollback/76_compact_results.down.sql. Les tournois déjà compactés restent portés par l'archive (75).
set local search_path=pg_catalog;
do $$ begin
  if to_regclass('bcr_archive.seated') is null then raise exception '75 doit être installée avant 76' using errcode='55000'; end if;
  if to_regclass('bcr_archive.compacted') is not null then raise exception '76 est déjà installée' using errcode='55000'; end if;
  if exists(select from (values ('bcr_app.day_items(uuid,date)','5e4d47c65279e7d06a54be38c55e6ab8'),('bcr_app.event_draw_matches(uuid)','4cc83900c8e35d54faec97bcc2759657'),
     ('bcr_app.journal_month_matches(date)','888ddae04732763cb6d1c7d1d651ca05'),('public.bcr_event_status_v1(uuid)','90dbbf899bb3bfbefc339281eacdd318'),
     ('bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text)','d6e61da814cc34c9635f5ced9cebcbfa'),('bcr_app.player_prominence(text,date)','4a82859b73e7246010f5a35d4b1781b0')) v(f,h)
    where (select md5(prosrc) from pg_proc where oid=to_regprocedure(v.f)) is distinct from v.h)
  then raise exception 'Une fonction de lecture a changé. Vérifier la version avant migration.' using errcode='55000'; end if;
end $$;

-- 2. Matchs archivés d'un tournoi ou d'un jour, avec l'état que publier leur aurait donné.
create function bcr_archive.day_log(p_tid uuid,p_from date default null,p_to date default null)
returns table(tid uuid,j date,ref text,etat text,recu timestamptz,detail jsonb)
language sql stable set search_path=pg_catalog as $$
 select d.tid,d.day,m.ref,case when m.detail->'special'='true'::jsonb then 'statut spécial' when m.detail->>'gagnant' is null then 'sans gagnant' else 'identités à rapprocher' end,d.read_at,m.detail
 from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) m
 where (p_tid is null or d.tid=p_tid) and d.day between coalesce(p_from,'-infinity') and coalesce(p_to,'infinity')
$$;

create or replace function bcr_app.day_items(p_event uuid, p_day date)
returns table(match text,status text,discipline text,round text,slot text,per_side integer,observed_at timestamptz)
language sql stable set search_path=pg_catalog as $$
  with seen as (
    select distinct on (ref) ref,etat,recu,detail,bool_or(etat='intégré') over (partition by ref) ever
    from bcr_actif.observations where tid=p_event and j=p_day order by ref,recu desc,version desc
  ), obs as (
    select * from seen
    -- 76 : match que seule l'archive porte encore.
    union all select a.ref,a.etat,a.recu,a.detail,false from bcr_archive.day_log(p_event,p_day,p_day) a where not exists(select from seen s where s.ref=a.ref)
  ), pub as (
    select rencontre,min(discipline) discipline,max(jsonb_array_length(roster))/2 per_side
    from bcr_stats.seats_v1 where tournoi=p_event and jour=p_day group by rencontre
  )
  select coalesce(p.rencontre,'off-'||o.ref),
    bcr_app.source_status(p.rencontre is not null,coalesce(o.ever,false),o.etat),
    coalesce(p.discipline,left(o.detail->>'tableau',200)),left(o.detail->>'tour',100),left(o.detail->>'bloc',100),
    coalesce(p.per_side,case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')/2 end),
    o.recu
  from obs o full join pub p on p.rencontre='off-'||o.ref
  -- 66 : journée passée, case d'horaire jamais jouée sous cette forme ou équipe incomplète : pas un match.
  where p.rencontre is not null or p_day>=(now() at time zone 'America/Toronto')::date
    or not (o.etat='sans gagnant' and not o.ever
      or case when jsonb_typeof(o.detail->'membres')='array' then jsonb_array_length(o.detail->'membres')<2
        or bcr_actif.equipe_seule(p_event,o.detail->>'tableau',jsonb_array_length(o.detail->'membres')) else false end)
$$;

do $$
declare x record; def text;
begin
 for x in select * from (values
  -- Tour d'un match : observation, sinon archive.
  ('bcr_app.event_draw_matches(uuid)','from bcr_actif.observations o where o.tid=p_event order by o.j,o.ref,o.recu desc)',
   'from (select tid,j,ref,recu,detail from bcr_actif.observations where tid=p_event union all select l.tid,l.j,l.ref,''-infinity'',l.detail from bcr_archive.day_log(p_event) l) o order by o.j,o.ref,o.recu desc)'),
  ('bcr_app.journal_month_matches(date)',E'from bcr_actif.observations o\n    where o.j>=p_month and o.j<(p_month+interval ''1 month'')::date',
   E'from (select tid,j,ref,recu,detail from bcr_actif.observations union all select l.tid,l.j,l.ref,''-infinity'',l.detail from bcr_archive.day_log(null,p_month,(p_month+interval ''1 month'')::date-1) l) o\n    where o.j>=p_month and o.j<(p_month+interval ''1 month'')::date'),
  ('public.bcr_event_status_v1(uuid)',E'union select j from bcr_actif.observations where tid=p_event',
   E'union select j from bcr_actif.observations where tid=p_event\n    union select day from bcr_archive.days where tid=p_event and n>0'),
  ('bcr_app.player_prominence(text,date)',E'from bcr_actif.participations\n          where id_bcr=p_player and jour>=p_since','from bcr_stats.seats_v1 where player=p_player and jour>=p_since'),
  -- 3. La photo garde sa clé vers participations.
  ('bcr_app.media_attribute(uuid,uuid,text[],uuid,date,text)','  if p_match is not null and exists(select from unnest(p_players) p where not exists(',
   E'  if p_match like ''off-%'' then\n    insert into bcr_actif.participations(tournoi,jour,rencontre,cote,place,id_bcr,nom,cle_locale,methode,nature)\n    select s.tournoi,s.jour,s.rencontre,s.side,s.position_in_side,s.player,r.nom,s.tournoi::text||''|''||s.player,''archive BCR'',''résultat''\n'
   ||E'      from bcr_stats.seats_v1 s join bcr_actif.registre r on r.id_bcr=s.player where s.tournoi=p_event and s.jour=p_day and s.rencontre=p_match on conflict do nothing;\n  end if;\n'
   ||'  if p_match is not null and exists(select from unnest(p_players) p where not exists(')) v(f,o,n) loop
  def:=pg_get_functiondef(x.f::regprocedure);
  if length(def)-length(replace(def,x.o,''))<>length(x.o) then raise exception 'Repère introuvable ou répété dans %.',x.f using errcode='55000'; end if;
  execute replace(def,x.o,x.n);
 end loop;
end $$;

-- 1. Bilan par tournoi. reason : null une fois compacté, sinon pourquoi il est resté.
create table bcr_archive.compacted (
  tid uuid primary key, checked_at timestamptz not null default clock_timestamp(), matches int not null, removed int not null, reason text
);
alter table bcr_archive.compacted enable row level security;
revoke all on bcr_archive.compacted from public,anon,authenticated,service_role;

create function bcr_archive.compact(p_max int default 20) returns jsonb
language plpgsql set search_path=pg_catalog as $$
declare t record; why text; n int; k int; removed int; done int:=0; kept int:=0; rows_ bigint:=0;
 old constant date:=(now() at time zone 'America/Toronto')::date-60;
begin
 if p_max not between 1 and 500 then raise exception 'limite invalide' using errcode='22023'; end if;
 -- Jamais pendant une actualisation ni un rapprochement.
 if not pg_try_advisory_xact_lock(63982572) or not pg_try_advisory_xact_lock(63982571) then return jsonb_build_object('busy',true); end if;
 for t in
  select o.tid,max(o.j) last from bcr_actif.observations o group by o.tid
  having max(o.j)<old and exists(select from bcr_archive.seated s where s.tid=o.tid)
   and not exists(select from bcr_archive.compacted c where c.tid=o.tid and c.reason is not null and c.checked_at>(select max(d.read_at) from bcr_archive.days d where d.tid=o.tid) and c.checked_at>now()-interval '30 days')
  order by max(o.j),o.tid limit p_max loop
  why:=null; n:=0; removed:=0;
  create temporary table if not exists compact_archive(day date,ref text,detail jsonb,joueurs jsonb) on commit drop;
  truncate pg_temp.compact_archive;
  insert into pg_temp.compact_archive
   select l.j,l.ref,l.detail,(select jsonb_agg(q.id_bcr order by q.i) from (
     select u.i,(select r.id_bcr from bcr_actif.registre r where r.cle_interne='member|'||u.num
       and bcr_actif.nom_cle(r.nom)=bcr_actif.nom_cle(regexp_replace(l.detail->'noms'->>(u.i::int-1),'( *\[[^]]*\])+$',''))) id_bcr
     from jsonb_array_elements_text(l.detail->'membres') with ordinality u(num,i)) q)
   from bcr_archive.day_log(t.tid) l;
  if exists(select from bcr_actif.participations p where p.tournoi=t.tid and p.rencontre like 'lot1-%') then why:='premier import';
  elsif exists(select from bcr_archive.days d where d.tid=t.tid and d.read_at<d.day+7) then why:='archive lue trop tôt';
  elsif exists(select from bcr_actif.resultats r where r.tournoi=t.tid and not exists(select from pg_temp.compact_archive a
     where a.ref=r.ref and a.day=r.jour and a.detail->>'tableau'=r.discipline and a.detail->'score'=r.manches and a.detail->>'gagnant'=r.vainqueur
      and a.detail->'special'='false'::jsonb and a.joueurs=r.joueurs)) then why:='résultat différent dans l''archive';
  elsif exists(select from bcr_stats.seats_v1 s where s.tournoi=t.tid and s.origine<>'collecte') then why:='origine historique';
  elsif exists(select from bcr_actif.observations o where o.tid=t.tid and o.etat<>'sans gagnant' and not exists(select from pg_temp.compact_archive a
     where a.day=o.j and (a.ref=o.ref or (a.detail->>'tableau'=o.detail->>'tableau' and a.detail->'membres' @> (o.detail->'membres') and o.detail->'membres' @> (a.detail->'membres')
       and jsonb_array_length(o.detail->'membres')>1)))) then why:='match absent de l''archive';
  -- Chaque match publié doit redevenir une place, par les règles de 75.
  elsif exists(select s.rencontre from bcr_stats.seats_v1 s where s.tournoi=t.tid except select 'off-'||v.ref from bcr_archive.valid_matches(array[t.tid]) v) then why:='place non reproduite';
  end if;
  select count(*) into n from bcr_actif.resultats r where r.tournoi=t.tid;
  if why is null then
   delete from bcr_actif.participations p where p.tournoi=t.tid and not exists(select from bcr_app.media_players m
     where m.event_id=p.tournoi and m.jour=p.jour and m.rencontre=p.rencontre); get diagnostics k=row_count; removed:=removed+k;
   delete from bcr_actif.resultats r where r.tournoi=t.tid; get diagnostics k=row_count; removed:=removed+k;
   delete from bcr_actif.reception r where r.tournoi=t.tid and r.source='Tournamentsoftware'; get diagnostics k=row_count; removed:=removed+k;
   delete from bcr_actif.observations o where o.tid=t.tid; get diagnostics k=row_count; removed:=removed+k;
   -- L'actualisation redonne les mêmes places depuis l'archive, cent tournois par passage. D'ici là, seated garde sa ligne,
   -- à relire : sans elle, les places d'un tournoi en attente disparaîtraient.
   update bcr_archive.seated s set read_at='-infinity' where s.tid=t.tid;
   done:=done+1; rows_:=rows_+removed;
  else kept:=kept+1; end if;
  insert into bcr_archive.compacted(tid,matches,removed,reason) values(t.tid,n,removed,why)
   on conflict(tid) do update set checked_at=clock_timestamp(),matches=excluded.matches,removed=excluded.removed,reason=excluded.reason;
 end loop;
 return jsonb_build_object('compactes',done,'gardes',kept,'lignes',rows_);
end $$;
revoke all on function bcr_archive.day_log(uuid,date,date),bcr_archive.compact(int) from public,anon,authenticated,service_role;

-- 4. Mardi : les tournois de la semaine terminée huit jours plus tôt. La lecture avance ensuite page par page, une seconde
-- entre deux pages. Compactage : 40 tournois par nuit. « bcr-staging-… » sur staging, « bcr-… » en production.
do $$
declare prefix text;
begin
 if to_regclass('cron.job') is null then return; end if;
 prefix:=case when exists(select from cron.job where jobname='bcr-staging-monitor') then 'bcr-staging-' else 'bcr-' end;
 perform cron.schedule(prefix||'archive','* * * * *','select bcr_archive.step(30,50)');
 perform cron.schedule(prefix||'archive-semaine','20 9 * * 2',$c$select bcr_archive.plan(date_trunc('week',current_date)::date-14,date_trunc('week',current_date)::date-8)$c$);
 perform cron.schedule(prefix||'archive-compactage','10 9 * * *','select bcr_archive.compact(40)');
end $$;
