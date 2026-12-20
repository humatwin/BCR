-- 43 • Collecte en direct des tournois principaux. Sur staging avec ses données réelles, transaction annulée.
-- Aucun appel réseau : pages d'essai de même structure que le site (comme db/tests/historique.sql), noms et numéros fictifs.
begin;
set local statement_timeout='60s';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.ev(i int) returns uuid language sql immutable as $$ select md5('t43-'||i)::uuid $$;
create function pg_temp.player(n text) returns text language sql immutable as $$
 select '<div class="match__row-title-value"><a href="/sport/player.aspx?id=x&amp;player=1" data-player-id="'||(abs(hashtext(n))%900+1)||'" class="nav-link"><span class="nav-link__value">'||n||'</span> </a></div>'
$$;
create function pg_temp.match(draw text,rnd text,a text[],b text[],ma text[],mb text[],won text,pts int[]) returns text language plpgsql immutable as $$
declare h text; m text:=''; i int; k text:='';
begin
 h:='<div class="match match--list"> <div class="match__header"> <a href="/sport/draw.aspx" class="nav-link"><span class="nav-link__value">'||draw||'</span></a>'
  ||' <span title="'||rnd||'" class="nav-link"><span class="nav-link__value">'||rnd||'</span></span> <span title="Duration: 30m | Court 1"></span> </div> <div class="match__body">'
  ||'<div class="match__row'||case when won='A' then ' has-won' else ' ' end||'">'||array_to_string(array(select pg_temp.player(x) from unnest(a) x),'')||'</div>'
  ||'<div class="match__row'||case when won='B' then ' has-won' else ' ' end||'">'||array_to_string(array(select pg_temp.player(x) from unnest(b) x),'')||'</div>'
  ||'</div> <div class="match__result">';
 for i in 1..coalesce(array_length(pts,1),0)/2 loop m:=m||'<ul class="points"> <li class="points__cell"> '||pts[2*i-1]||' </li> <li class="points__cell"> '||pts[2*i]||' </li> </ul>'; end loop;
 for i in 1..cardinality(ma) loop k:=k||'&amp;T1P'||i||'MemberID='||ma[i]; end loop;
 for i in 1..cardinality(mb) loop k:=k||'&amp;T2P'||i||'MemberID='||mb[i]; end loop;
 return h||m||'</div> <div class="match__btn"><a href="/head-2-head?OrganizationCode=x'||k||'">H2H</a></div> <div class="match__footer"></div> </div>';
end $$;
create function pg_temp.day_page(tid uuid,d date,body text) returns text language sql immutable as $$
 select '<html><a href="/tournament/'||tid||'/matches/'||to_char(d,'YYYYMMDD')||'">'||to_char(d,'FMMonth FMDD, YYYY')||'</a>'
  ||'<div class="match-group__header">9:00 AM</div><ul><li class="match-group__item">'||body||'</li></ul></html>'
$$;

-- Calendrier d'essai autour du 2026-12-20 (Montréal) : ABC (principal), Badminton Canada (principal),
-- club (autre), ABC annulé, ABC trop long, ABC terminé depuis plus de 7 jours.
insert into bcr_sync.tournaments(batch,tid,title,organizer,city,date_raw,starts_on,ends_on,search_key)
select (select max(batch) from bcr_sync.tournaments),pg_temp.ev(i),t,o,'Essai','',s::date,e::date,'essai 43'
from (values (1,'ABC 9 - Essai 2026 - Yonex','Badminton Québec','2026-12-18','2026-12-20'),
             (2,'2026 Essai Junior Elite','Badminton Canada','2026-12-19','2026-12-21'),
             (3,'Club Essai Open','Badminton Ontario','2026-12-19','2026-12-20'),
             (4,'ABC 8 - Essai (Cancelled)','Badminton Québec','2026-12-19','2026-12-20'),
             (5,'ABC 7 - Essai long','Badminton Québec','2026-12-10','2026-12-20'),
             (6,'ABC 6 - Essai ancien','Badminton Québec','2026-12-05','2026-12-06')) v(i,t,o,s,e);

-- 1. Planification : seulement les principaux, du jour - 7 au lendemain, 8 jours au plus, non annulés.
select bcr_actif.principaux_planifier(date '2026-12-20');
select pg_temp.check_ok((select count(*) from bcr_actif.journees where tid=pg_temp.ev(1))=3,'ABC : trois journées');
select pg_temp.check_ok((select count(*) from bcr_actif.journees where tid=pg_temp.ev(2))=3,'Badminton Canada : lendemain compris');
select pg_temp.check_ok(not exists(select from bcr_actif.journees where tid in (pg_temp.ev(3),pg_temp.ev(4),pg_temp.ev(5),pg_temp.ev(6))),
  'club, annulé, trop long et ancien écartés');
select pg_temp.check_ok(bcr_actif.principaux_planifier(date '2026-12-20')=0,'replanification sans doublon');

-- 2. Réponses du site : refus (401/403/429 et erreurs), page d'un autre tournoi, page vide.
select bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-19',429,'<html></html>',timestamp '2026-12-20 11:00');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(1) and j='2026-12-19' and etat='HTTP 429' and erreurs=1
  and prochaine>now()),'HTTP 429 noté, nouvel essai plus tard');
select bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-18',null,null,timestamp '2026-12-20 11:00');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(1) and j='2026-12-18' and etat='HTTP ?' and erreurs=1),'échec réseau noté');
select bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-18',200,pg_temp.day_page(pg_temp.ev(2),date '2026-12-18',''),timestamp '2026-12-20 11:00');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(1) and j='2026-12-18' and etat='page non confirmée' and erreurs=2),'page d''un autre tournoi refusée');
select bcr_actif.principaux_appliquer(pg_temp.ev(2),date '2026-12-21',200,'<html>'||pg_temp.ev(2)||' Draws not published</html>',timestamp '2026-12-20 11:00');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(2) and j='2026-12-21' and etat='vide' and erreurs=0 and n=0
  and prochaine between now()+interval '59 minutes' and now()+interval '61 minutes'),'lendemain vide : pas une erreur, relu dans une heure');
select bcr_actif.principaux_appliquer(pg_temp.ev(2),date '2026-12-20',200,'<html>'||pg_temp.ev(2)||'</html>',timestamp '2026-12-20 11:00');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(2) and j='2026-12-20' and etat='vide' and erreurs=0
  and prochaine<=now()+interval '1 minute'),'jour même vide : relu dans la minute');

-- 3. Page réelle : simple, double, match à venir, statut spécial ; identités inconnues mises de côté (jamais le nom seul).
create temporary table pg_temp.p1 as select pg_temp.day_page(pg_temp.ev(1),date '2026-12-20',
   pg_temp.match('SMA','Final',array['Alex Essai'],array['Bruno Essai'],array['ZZ90001'],array['ZZ90002'],'A',array[21,15,21,18])
 ||pg_temp.match('DMA','Semi final',array['Alex Essai','Carl Essai'],array['Bruno Essai','Dan Essai'],array['ZZ90001'],array['ZZ90002','ZZ90004'],'B',array[18,21,21,19,15,21])
 ||pg_temp.match('SFA','Final',array['Iris Essai'],array['Jade Essai'],array['ZZ90009'],array['ZZ90010'],null,array[]::int[])
 ||replace(pg_temp.match('SFA','Semi final',array['Iris Essai'],array['Kim Essai'],array['ZZ90009'],array['ZZ90011'],'A',array[21,5]),'match__footer','Walkover match__footer')) h;
select pg_temp.check_ok(bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-20',200,h,timestamp '2026-12-20 11:00') like '% 4','quatre matchs lus') from pg_temp.p1;
select pg_temp.check_ok((select count(*) from bcr_actif.observations where tid=pg_temp.ev(1) and j='2026-12-20')=4,'quatre observations');
select pg_temp.check_ok(exists(select from bcr_actif.observations where tid=pg_temp.ev(1) and etat='identités à rapprocher' and detail->>'tableau'='SMA')
  and exists(select from bcr_actif.observations where tid=pg_temp.ev(1) and etat='sans gagnant')
  and exists(select from bcr_actif.observations where tid=pg_temp.ev(1) and etat='statut spécial'),'états : à rapprocher, à venir, spécial');
select pg_temp.check_ok(not exists(select from bcr_actif.reception where tournoi=pg_temp.ev(1)),'rien d''intégré sans identité');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(1) and j='2026-12-20' and etat='ok' and n=4 and erreurs=0
  and prochaine<=now()+interval '1 minute'),'jour même relu dans la minute');
select pg_temp.check_ok((select count(*) from public.bcr_event_day_v1(pg_temp.ev(1),date '2026-12-20') x, jsonb_array_elements(x->'items'))=4,
  'journée visible dans l''app (bcr_event_day_v1)');
select pg_temp.check_ok(exists(select from jsonb_array_elements(public.bcr_event_status_v1(pg_temp.ev(1))->'days') d where d->>'day'='2026-12-20'),
  'journée listée par bcr_event_status_v1');

-- 4. Relecture identique : aucune nouvelle observation. Correction de score : nouvelle version, ancienne conservée.
select bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-20',200,h,timestamp '2026-12-20 11:05') from pg_temp.p1;
select pg_temp.check_ok((select count(*) from bcr_actif.observations where tid=pg_temp.ev(1))=4,'relecture sans doublon');
select bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-20',200,replace(h,'> 18 <','> 19 <'),timestamp '2026-12-20 11:06') from pg_temp.p1;
select pg_temp.check_ok((select count(*) from bcr_actif.observations where tid=pg_temp.ev(1))=6
  and (select count(distinct ref) from bcr_actif.observations where tid=pg_temp.ev(1))=4,'correction : nouvelle version de la même rencontre');

-- 5. Page partielle (moins de 70 % des matchs déjà vus) : refusée, données gardées.
select bcr_actif.principaux_appliquer(pg_temp.ev(1),date '2026-12-20',200,pg_temp.day_page(pg_temp.ev(1),date '2026-12-20',
  pg_temp.match('SMA','Final',array['Alex Essai'],array['Bruno Essai'],array['ZZ90001'],array['ZZ90002'],'A',array[21,15,21,17])),timestamp '2026-12-20 11:07');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(1) and j='2026-12-20' and etat='page partielle' and erreurs=1 and n=4),
  'page partielle refusée');

-- 6. Bornes de date : après 23 h, le jour même est relu dans 2 h ; la veille dans 12 h ; avant, dans 10 jours.
select bcr_actif.principaux_appliquer(pg_temp.ev(2),date '2026-12-19',200,pg_temp.day_page(pg_temp.ev(2),date '2026-12-19',
  pg_temp.match('SM U19','Final',array['Alex Essai'],array['Bruno Essai'],array['ZZ90001'],array['ZZ90002'],'A',array[21,15,21,18])),timestamp '2026-12-20 23:30');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(2) and j='2026-12-19' and etat='ok'
  and prochaine between now()+interval '11 hours' and now()+interval '13 hours'),'veille relue dans 12 h');

-- 7. Pause de 24 h après un refus du site : aucune lecture réseau.
update bcr_actif.journees set etat='HTTP 403',lu=now() where tid=pg_temp.ev(1) and j='2026-12-18';
select pg_temp.check_ok(bcr_actif.collecter_principaux()='pause source','pause après 403');

-- 8. Statistiques : sans nouveau match validé depuis la dernière actualisation, rien n'est recalculé.
do $$ begin
  if not exists(select from bcr_actif.reception r, bcr_stats.snapshot_v1 s where s.singleton and r.etat='intégré' and r.recu>s.refreshed_at) then
    perform pg_temp.check_ok(bcr_stats.refresh_if_new_v1()->>'unchanged'='true','aucune actualisation inutile');
  else raise notice 'nouveaux matchs validés : contrôle 8 ignoré (il lancerait une actualisation complète)'; end if;
end $$;

-- 9. Droits : aucune des nouvelles fonctions n'est ouverte aux clients.
select pg_temp.check_ok(not has_function_privilege(r,f,'execute'),'fonction fermée '||f||' à '||r)
from unnest(array['anon','authenticated']) r,
     unnest(array['bcr_actif.principaux_planifier(date)','bcr_actif.principaux_appliquer(uuid,date,integer,text,timestamp)',
                   'bcr_actif.collecter_principaux()','bcr_stats.refresh_if_new_v1()']) f;

-- 10. Tâches planifiées : trois, actives, staging seulement.
select pg_temp.check_ok((select count(*) from cron.job where active and jobname in ('bcr-staging-principaux-matchs','bcr-staging-identites','bcr-staging-stats'))=3,
  'trois tâches actives');
select pg_temp.check_ok(not exists(select from cron.job where jobname in ('bcr-matchs-ca','bcr-identites')),'pas de tâche de production');

select 'Suite 43 réussie' resultat;
rollback;
