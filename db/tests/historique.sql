-- Reprise de l'historique tournamentsoftware. En entier, sur staging vide (lecture Badminton Canada tolérée), après
-- db/historique.sql. Aucun appel réseau : les pages sont des pages d'essai de même structure que le site, noms fictifs.
begin;
set local statement_timeout='120s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users) or exists(select from bcr_app.users)
    or exists(select from bcr_actif.reception) or exists(select from bcr_actif.registre) or exists(select from bcr_actif.observations)
    or exists(select from bcr_sync.runs where src not in ('bc')) or exists(select from bcr_sync.history_queue)
    or exists(select from bcr_app.rating_events)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.ev(i int) returns uuid language sql immutable as $$ select md5('hist-'||i)::uuid $$;

-- Pages d'essai.
create function pg_temp.item(id uuid,title text,sub text,d1 text,d2 text) returns text language sql immutable as $$
 select '<li class="list__item"> <div class="media"> <div class="media__wrapper"> <a href="/sport/tournament?id='||upper(id::text)||'" class="media__img" >'
  ||'</a> <div class="media__content"> <h4 class="media__title"> <a href="/sport/tournament?id='||upper(id::text)||'" title="'||title||'" class="media__link" >'
  ||' <span class="nav-link__value">'||title||'</span> </a> </h4> <small class="media__subheading"> <span class="nav-link"> <svg class="icon-marker nav-link__prefix"></svg>'
  ||' <span class="nav-link__value"> '||sub||' </span> </span> </small> <small class="media__subheading media__subheading--muted"> <span class="nav-link__value">'
  ||' <time datetime="'||d1||' 00:00">'||d1||'</time>'||coalesce(' to <time datetime="'||d2||' 23:59">'||d2||'</time>','')||' </span> </small> </div> </div> </div> </li>'
$$;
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
 for i in 1..array_length(pts,1)/2 loop m:=m||'<ul class="points"> <li class="points__cell"> '||pts[2*i-1]||' </li> <li class="points__cell"> '||pts[2*i]||' </li> </ul>'; end loop;
 for i in 1..cardinality(ma) loop k:=k||'&amp;T1P'||i||'MemberID='||ma[i]; end loop;
 for i in 1..cardinality(mb) loop k:=k||'&amp;T2P'||i||'MemberID='||mb[i]; end loop;
 return h||m||'</div> <div class="match__btn"><a href="/head-2-head?OrganizationCode=x'||k||'">H2H</a></div> <div class="match__footer"></div> </div>';
end $$;
create function pg_temp.day_page(tid uuid,d date,body text) returns text language sql immutable as $$
 select '<html><a href="/tournament/'||tid||'/matches/'||to_char(d,'YYYYMMDD')||'">'||to_char(d,'FMMonth FMDD, YYYY')||'</a>'
  ||'<div class="match-group__header">9:00 AM</div><ul><li class="match-group__item">'||body||'</li></ul></html>'
$$;

-- 1. Règle des tournois reconnus : international à l'étranger exclu, international au Canada compté.
select pg_temp.check_ok(bcr_app.rating_body_rule('Hong Kong Open 2026','Badminton Canada International') is null,'international étranger');
select pg_temp.check_ok(bcr_app.rating_body_rule('2026 YONEX Canadian International Challenge','Badminton Canada International')='canada','international au Canada');
select pg_temp.check_ok(bcr_app.rating_body_rule('2026 YONEX Manitoba Junior Elite','Badminton Canada')='canada','Badminton Canada');
select pg_temp.check_ok(bcr_app.rating_body_rule('Junior 4 - Lachine','Badminton Québec')='quebec'
  and bcr_app.rating_body_rule('ABC 1 - Sherbrooke','Québec')='quebec' and bcr_app.rating_body_rule('Escale double','RSEQ-Mauricie')='rseq','Québec et RSEQ');
select pg_temp.check_ok(bcr_app.rating_body_rule('2026 Island Open','Badminton BC') is null
  and bcr_app.rating_body_rule('KCBC Ladder','K.C. Badminton Club') is null,'autres organisateurs exclus');

-- 2. Lecteur de la recherche.
create temporary table pg_temp.search_html as select
 pg_temp.item(pg_temp.ev(1),'ABC 1 - Essai 2025 - Yonex','Badminton Qu&#233;bec | Sherbrooke','2025-10-04','2025-10-05')
 ||pg_temp.item(pg_temp.ev(2),'Hong Kong Open 2025','Badminton Canada International | Hong Kong, China','2025-10-07','2025-10-12')
 ||pg_temp.item(pg_temp.ev(3),'KCBC Ladder','K.C. Badminton Club | Markham','2025-10-11',null)
 ||pg_temp.item(pg_temp.ev(4),'Badminton universitaire 2025-2026','RSEQ | Montr&#233;al','2025-10-01','2026-03-15')
 ||pg_temp.item(pg_temp.ev(5),'Cancelled - Junior Essai','Badminton Qu&#233;bec | Laval','2025-10-18','2025-10-19') h;
select pg_temp.check_ok((select count(*) from bcr_sync.history_search_items(h) ) =5,'cinq tournois lus') from pg_temp.search_html;
select pg_temp.check_ok(exists(select from pg_temp.search_html, bcr_sync.history_search_items(h) x where x.tid=pg_temp.ev(1)
  and x.title='ABC 1 - Essai 2025 - Yonex' and x.organizer='Badminton Québec' and x.city='Sherbrooke' and x.starts_on='2025-10-04' and x.ends_on='2025-10-05'),'champs du tournoi');
select pg_temp.check_ok(exists(select from pg_temp.search_html, bcr_sync.history_search_items(h) x where x.tid=pg_temp.ev(3) and x.starts_on=x.ends_on and x.city='Markham'),'tournoi d''un jour');
select pg_temp.check_ok(exists(select from pg_temp.search_html, bcr_sync.history_search_items(h) x where x.tid=pg_temp.ev(2) and x.city='Hong Kong, China'),'pays conservé');
select pg_temp.check_ok(not exists(select from bcr_sync.history_search_items('<html>vide</html>')),'page vide');

-- 3. Démarrage et file.
create temporary table pg_temp.run as select bcr_sync.history_start(date '2025-09-01',date '2025-12-01') id;
select pg_temp.check_ok((select count(*) from bcr_sync.history_queue where kind='search' and page=7)=13
  and exists(select from bcr_sync.history_queue where kind='search' and month='2025-12-01' and page=1),'une recherche par semaine, dernière plage raccourcie');
do $$ begin perform bcr_sync.history_start(); raise exception 'second démarrage accepté'; exception when raise_exception then
  if sqlerrm not like '%déjà en cours%' then raise; end if; end $$;
select pg_temp.check_ok(bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='search' and month='2025-09-29'),200,h)=5,'recherche appliquée') from pg_temp.search_html;
select pg_temp.check_ok((select count(*) from bcr_sync.tournaments t join pg_temp.run r on t.batch=r.id)=5,'tournois enregistrés');
select pg_temp.check_ok((select array_agg(tid order by tid) from bcr_sync.history_queue where kind='index')=(select array_agg(x order by x) from unnest(array[pg_temp.ev(1),pg_temp.ev(4)]) x),'seuls ABC et RSEQ à lire (international étranger, club et annulé écartés)');
select pg_temp.check_ok((select count(*) from bcr_sync.history_queue where kind='search' and page=1)=1,'plage incomplète : pas de découpage');
-- Plage pleine (50 résultats) : redécoupée jour par jour ; une journée pleine est signalée.
select bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='search' and month='2025-11-03' and page=7),200,
  (select string_agg(pg_temp.item(pg_temp.ev(100+i),'Club '||i,E'Club\r\n  | Laval','2025-11-0'||(3+i%7),null),'') from generate_series(1,50) i));
select pg_temp.check_ok((select count(*) from bcr_sync.history_queue where kind='search' and page=1 and month between '2025-11-03' and '2025-11-09')=7,'découpage par jour');
select pg_temp.check_ok((select organizer from bcr_sync.tournaments where tid=pg_temp.ev(101))='Club','espaces de l''organisateur normalisés');
select bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='search' and month='2025-11-03' and page=1),200,
  (select string_agg(pg_temp.item(pg_temp.ev(200+i),'Club '||i,'Club | Laval','2025-11-03',null),'') from generate_series(1,50) i));
select pg_temp.check_ok((select reason from bcr_sync.history_queue where kind='search' and month='2025-11-03' and page=1) like 'plafond%','journée pleine signalée');
do $$ begin perform bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='search' and month='2025-11-10'),500,'x');
  raise exception 'erreur HTTP acceptée'; exception when raise_exception then if sqlerrm not like 'HTTP 500' then raise; end if; end $$;

-- 4. Index : seules les journées de la période et déjà jouées.
select pg_temp.check_ok(bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='index' and tid=pg_temp.ev(1)),200,
  '<a href="/tournament/'||pg_temp.ev(1)||'/matches/20251004">a</a><a href="/tournament/'||pg_temp.ev(1)||'/matches/20251005">b</a><a href="/tournament/'||pg_temp.ev(1)||'/matches/20251004">a</a>'
  ||'<a href="/tournament/'||pg_temp.ev(9)||'/matches/20251006">autre</a>')=2,'deux journées');
select pg_temp.check_ok(bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='index' and tid=pg_temp.ev(4)),200,
  '<a href="/tournament/'||pg_temp.ev(4)||'/matches/20250920">avant</a><a href="/tournament/'||pg_temp.ev(4)||'/matches/20251101">pendant</a>')=1,'journée hors tournoi écartée');
do $$ begin perform bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='index' and tid=pg_temp.ev(4)),200,'<html>autre</html>');
  raise exception 'index non confirmé accepté'; exception when raise_exception then if sqlerrm not like 'tournoi non confirmé' then raise; end if; end $$;

-- 5. Journées : simple, double, homonymes, statut spécial ; date vérifiée.
create temporary table pg_temp.d1 as select pg_temp.day_page(pg_temp.ev(1),date '2025-10-04',
   pg_temp.match('SM A','Final',array['Alex Essai'],array['Bruno Essai'],array['QC90001'],array['QC90002'],'A',array[21,15,21,18])
 ||pg_temp.match('DM A','Semi final',array['Alex Essai','Carl Essai'],array['Bruno Essai','Dan Essai'],array['QC90001','QC90003'],array['QC90002','QC90004'],'B',array[18,21,21,19,15,21])
 ||pg_temp.match('SM B','Final',array['Eric Pareil'],array['Felix Essai'],array['QC90005'],array['QC90006'],'A',array[21,10,21,12])
 ||pg_temp.match('SM B','Semi final',array['Eric Pareil'],array['Gus Essai'],array['QC90007'],array['QC90008'],'A',array[21,10,21,12])
 ||pg_temp.match('SD A','Final',array['Iris Essai'],array['Jade Essai'],array['QC90009'],array['QC90010'],'A',array[21,5])
 ||replace(pg_temp.match('SD A','Semi final',array['Iris Essai'],array['Kim Essai'],array['QC90009'],array['QC90011'],'A',array[21,5]),'match__footer','Walkover match__footer')) h;
do $$ begin perform bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='day' and day='2025-10-05'),200,(select h from pg_temp.d1));
  raise exception 'mauvaise date acceptée'; exception when raise_exception then if sqlerrm not like 'page ou date non confirmée' then raise; end if; end $$;
select pg_temp.check_ok(bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='day' and day='2025-10-04'),200,h)=6,'six matchs lus') from pg_temp.d1;
select pg_temp.check_ok((select count(*) from bcr_actif.observations where etat='identités à rapprocher')=4
  and exists(select from bcr_actif.observations where etat='statut spécial') and exists(select from bcr_actif.observations where etat='à vérifier'),'états des observations');
select pg_temp.check_ok(exists(select from bcr_actif.journees where tid=pg_temp.ev(1) and j='2025-10-04' and n=6),'journée enregistrée');

-- Étiquette de statut : « Gus Essai [Q] » est le même joueur que « Gus Essai ».
-- Identifiant local (club, école) : le même nom avec un numéro provincial n'est pas un homonyme.
select bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='day' and day='2025-10-05'),200,
  pg_temp.day_page(pg_temp.ev(1),date '2025-10-05',
    pg_temp.match('SM C','Final',array['Gus Essai [Q]'],array['Lou Essai [WC]'],array['QC90008'],array['QC90012'],'B',array[19,21,18,21])
  ||pg_temp.match('SM D','Final',array['Max Local'],array['Ned Essai'],array['QC90013'],array['QC90014'],'A',array[21,11,21,13])
  ||pg_temp.match('SM D','Semi final',array['Max Local'],array['Oz Essai'],array['SHA1'],array['QC90015'],'A',array[21,11,21,13])));

-- 6. Rapprochement : numéros et noms cohérents ; homonymes (même nom, deux numéros) mis de côté.
select pg_temp.check_ok((bcr_actif.rapprocher_historique()->>'traites')::int=4,'quatre matchs rapprochés');
select pg_temp.check_ok(exists(select from bcr_actif.registre where cle_interne='member|QC90013') and not exists(select from bcr_actif.registre where cle_interne='member|SHA1'),'numéro provincial retenu, identifiant local écarté');
select pg_temp.check_ok((select count(*) from bcr_actif.registre)=8 and not exists(select from bcr_actif.registre where nom='Eric Pareil'),'huit fiches, homonymes écartés');
select pg_temp.check_ok(exists(select from bcr_actif.registre where nom='Lou Essai') and not exists(select from bcr_actif.registre where nom like '%[%'),'étiquettes retirées du nom');
select pg_temp.check_ok((select count(*) from bcr_actif.resultats)=4 and (select count(*) from bcr_actif.participations)=10,'résultats et participations');
select pg_temp.check_ok((select vainqueur from bcr_actif.resultats where discipline='DM A')='B'
  and (select manches from bcr_actif.resultats where discipline='DM A')='[[18,21],[21,19],[15,21]]','côté et score conservés');
select pg_temp.check_ok((select count(*) from bcr_actif.observations where etat='identités à rapprocher')=3,'homonymes et identifiant local restent en attente');
-- Relecture identique : rien de nouveau.
select bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='day' and day='2025-10-04'),200,h) from pg_temp.d1;
select pg_temp.check_ok((select count(*) from bcr_actif.observations)=9 and (select count(*) from bcr_actif.resultats)=4,'relecture sans doublon');
select pg_temp.check_ok((bcr_actif.rapprocher_historique()->>'traites')::int=0 and (select count(*) from bcr_actif.registre)=8,'second rapprochement sans effet');

-- 7. Cote : le tournoi ABC compte, la cote apparaît.
select bcr_stats.refresh_v1();
select pg_temp.check_ok(exists(select from bcr_stats.ratings_v2 v join bcr_actif.registre r on r.id_bcr=v.player where r.nom='Alex Essai'),'cote v2 calculée');
-- Correction à la source : le simple change de score, il sort des statistiques.
select bcr_sync.history_apply((select id from bcr_sync.history_queue where kind='day' and day='2025-10-04'),200,
  pg_temp.day_page(pg_temp.ev(1),date '2025-10-04',pg_temp.match('SM A','Final',array['Alex Essai'],array['Bruno Essai'],array['QC90001'],array['QC90002'],'A',array[21,15,21,19])));
select pg_temp.check_ok((select count(distinct version) from bcr_actif.observations where ref=(select ref from bcr_actif.resultats where discipline='SM A'))=2,'nouvelle version observée');

-- 8. Étape sans réseau impossible ici ; bilan et purge.
select pg_temp.check_ok((bcr_sync.history_report()->>'profiles')::int=8,'bilan');
select bcr_sync.history_purge();
select pg_temp.check_ok(not exists(select from bcr_actif.registre) and not exists(select from bcr_actif.observations)
  and not exists(select from bcr_sync.history_queue) and not exists(select from bcr_sync.runs where src='ts')
  and not exists(select from bcr_stats.ratings_v2),'purge complète');

-- 9. Droits : rien d'accessible aux clients.
select pg_temp.check_ok(not has_function_privilege('anon','bcr_sync.history_step(int)','execute')
  and not has_function_privilege('authenticated','bcr_actif.rapprocher_historique(date)','execute')
  and not has_table_privilege('anon','bcr_sync.history_queue','select'),'privilèges');
select 'bcr_historique = OK' result;
rollback;
