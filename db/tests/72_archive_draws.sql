-- Suite 72, en une transaction annulée, après 72. Pages et noms fictifs, aucun réseau.
begin;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select '00000000-0000-4000-8000-000000000072'::uuid $$;
create function pg_temp.item(k text,s int default null) returns bigint language sql as $$ select id from bcr_archive.queue where kind=k and tid=pg_temp.t() and span is not distinct from s $$;
create function pg_temp.j(n text) returns text language sql as $$ select '<a href="/x" data-player-id="7" data-club-id="1" class="nav-link"><span class="nav-link__value">'||n||'</span></a>' $$;
create function pg_temp.r(noms text[],gagne boolean) returns text language sql as $$ select '<div class="match__row '||case when gagne then 'has-won' else '' end||'"><div class="match__row-title">'||coalesce((select string_agg(pg_temp.j(n),'') from unnest(noms) n),'')||'</div></div>' $$;
create function pg_temp.g(titre text) returns text language sql as $$ select '<h4 class="module-divider"><div class="module-divider__body"><span class="nav-link"><span class="nav-link__value">'||titre||'</span></span></div></h4><ul class="match-group">' $$;
create function pg_temp.m(tour text,a text[],b text[],gagnant text,manches text,mem text,pied text,extra text default '') returns text language sql as $$
 select '<li class="match-group__item" id="match_1"><div class="match"><div class="match__header"><span title="'||tour||'" class="nav-link"><span class="nav-link__value">'||tour||'</span></span><span class="x" title="Duration: 19m"></span></div><div class="match__body"><div class="match__row-wrapper">'
  ||pg_temp.r(a,gagnant='A')||pg_temp.r(b,gagnant='B')||'</div>'||extra||'<div class="match__result">'
  ||coalesce((select string_agg('<ul class="points"> <li class="points__cell "> '||split_part(x,'-',1)||' </li> <li class="points__cell points__cell--won"> '||split_part(x,'-',2)||' </li> </ul>','') from unnest(string_to_array(manches,' ')) x),'')
  ||'</div><div class="match__btn"><a href="/head-2-head?'||coalesce(mem,'')||'">H2H</a></div></div>'||case when pied is null then '' else '<div class="match__footer"><ul class="match__footer-list"><li class="match__footer-list-item"><span class="nav-link__value">'||pied||'</span></div>' end||'</div></li>' $$;
insert into bcr_archive.tournaments(tid,title,starts_on,ends_on) values(pg_temp.t(),'Tableaux seulement','2001-01-12','2001-01-13');
insert into bcr_archive.queue(kind,tid) values('index',pg_temp.t());
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('index'),200,'/tournament/'||pg_temp.t()||'/Matches')=0,'aucune journée');
select pg_temp.check_ok(pg_temp.item('draws') is not null,'tableaux demandés');
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('draws'),200,'<h3>Draws</h3>'||(select string_agg('<a href="draw.aspx?id='||upper(pg_temp.t()::text)||'&draw='||n||'" class="nowrap">'||nom||'</a>','') from (values(3,'SD A - Group A'),(8,'DD B')) v(n,nom)))=2,'liste des tableaux');
do $$ begin perform bcr_archive.apply(pg_temp.item('draw',3),200,'<!DOCTYPE html> 404'); raise exception 'Échec page 404'; exception when raise_exception then if sqlerrm<>'tableau non confirmé' then raise; end if; end $$;
-- Deux pages : la première annonce la suite, rien n'est rangé avant la fin du tournoi.
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('draw',3),200,'<form action="/x?tabindex=1&amp;pageNum=2&amp;drawid=3">'||pg_temp.g('January 12, 2001')
  ||pg_temp.m('Round 1','{Ana Un [1]}','{Bo Deux}','B','15-21 19-21','T1P1MemberID=ZZ7201&amp;T2P1MemberID=ZZ7202','Fri 2001-01-12 9:00 AM')
  ||pg_temp.m('Round 2','{Ana Un [1]}','{Cé Trois}','A','','T1P1MemberID=ZZ7201&amp;T2P1MemberID=ZZ7203','Fri 2001-01-12','<span>Walkover</span>'))=2,'première page');
select pg_temp.check_ok((select state='todo' and page=2 from bcr_archive.queue where id=pg_temp.item('draw',3)) and not exists(select from bcr_archive.days where tid=pg_temp.t()),'suite attendue');
-- Joué sans date, exemption en double (deux noms, une seule équipe), jamais joué.
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('draw',3),200,pg_temp.g('Played')||pg_temp.m('Final','{Bo Deux}','{Ana Un [1]}','A','21-17','T1P1MemberID=ZZ7202&amp;T2P1MemberID=ZZ7201',null)
  ||pg_temp.m('Round 1','{Dé Quatre,Eve Cinq}',null,'A','',null,null)||pg_temp.g('Not yet planned')||pg_temp.m('Final','{Bo Deux}','{Ana Un}',null,'',null,null))=3,'seconde page');
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('draw',8),200,pg_temp.g('January 13, 2001')||pg_temp.m('Final','{Ana Un,Cé Trois}','{Bo Deux,Dé Quatre}','A','21-3 21-4','T1P1MemberID=ZZ7201&amp;T1P2MemberID=ZZ7203&amp;T2P1MemberID=ZZ7202&amp;T2P2MemberID=ZZ7204','Sat 2001-01-13 10:30 AM'))=1,'dernier tableau');
create temp view rendu as select d.day,m.detail v from bcr_archive.days d cross join lateral bcr_archive.day_matches(d.id) m where d.tid=pg_temp.t();
select pg_temp.check_ok((select count(*)=4 and count(*) filter(where day='2001-01-12')=3 from rendu),'quatre matchs rangés');
select pg_temp.check_ok((select v from rendu where v->>'tour'='Round 1')='{"bloc":"9:00 AM","lieu":"19m","noms":["Ana Un [1]","Bo Deux"],"tour":"Round 1","score":[[15,21],[19,21]],"gagnant":"B","membres":["ZZ7201","ZZ7202"],"special":false,"tableau":"SD A - Group A"}','neuf champs');
select pg_temp.check_ok((select v->>'bloc'='' and v->>'special'='true' and v->'score'='null' from rendu where v->>'tour'='Round 2'),'forfait, heure absente');
select pg_temp.check_ok((select v->'bloc'='null' and v->>'gagnant'='A' from rendu where v->>'tour'='Final' and v->>'tableau'='SD A - Group A'),'jour non publié : signalé');
select pg_temp.check_ok((select v->'score'='[[21,3],[21,4]]' and jsonb_array_length(v->'membres')=4 from rendu where day='2001-01-13'),'double');
select pg_temp.check_ok(not exists(select from bcr_archive.queue where tid=pg_temp.t() and pending is not null),'attente vidée');
-- Une journée lue à sa propre page n'est jamais remplacée par les tableaux.
insert into bcr_archive.queue(kind,tid,day,state) values('day',pg_temp.t(),'2001-01-13','done');
update bcr_archive.queue set pending='[["2001-01-13",{"bloc":"","lieu":null,"noms":["X","Y"],"tour":null,"score":null,"gagnant":"A","membres":[],"special":true,"tableau":"DD B"}]]' where id=pg_temp.item('draw',8);
select pg_temp.check_ok(bcr_archive.close_draws(pg_temp.t())=0 and (select v->'score'='[[21,3],[21,4]]' from rendu where day='2001-01-13'),'page par jour gardée');
select pg_temp.check_ok(not has_function_privilege('authenticated','bcr_archive.close_draws(uuid)','execute') and not has_function_privilege('anon','bcr_archive.read_draw(text,text)','execute'),'privé');
rollback;
