-- Suite 77, en une transaction annulée, après 77 : tournoi de la suite 73. Noms fictifs.
begin;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select '00000000-0000-4000-8000-000000000073'::uuid $$;
insert into bcr_actif.registre(nom,cle_interne) values('Ana Un','member|ZZ7301'),('Bo Deux','member|ZZ7302'),('Cé Trois','member|ZZ7303'),('Dé Cachée','member|ZZ7304');
create function pg_temp.f(n text) returns text language sql as $$ select id_bcr from bcr_actif.registre where cle_interne='member|'||n $$;
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.f('ZZ7304'),false);
insert into bcr_archive.tournaments(tid,title,city,starts_on,ends_on) values(pg_temp.t(),'Open fictif','Regina','2011-02-12','2011-02-13');
create function pg_temp.m(noms text,mem text,g text,sc jsonb,bloc text,sp boolean default false) returns jsonb language sql as $$ select jsonb_build_object('bloc',bloc,'lieu','20m | Gym - 2','noms',string_to_array(noms,','),'membres',string_to_array(mem,','),'tour','Round 1','tableau',case when array_length(string_to_array(noms,','),1)=2 then 'SD A' else 'DX A' end,'score',sc,'gagnant',g,'special',sp) $$;
select bcr_archive.store_day(pg_temp.t(),'2011-02-12',jsonb_build_array(
 pg_temp.m('Ana Un [1],Bo Deux','ZZ7301,ZZ7302','A','[[21,3],[21,4]]','9:00 AM'),
 pg_temp.m('Bo Deux,ANA UN','ZZ7302,ZZ7301','A',null,'',true),
 pg_temp.m('Ana Un,Cé Trois,Bo Deux,Dé Cachée','ZZ7301,ZZ7303,ZZ7302,ZZ7304','B','[[3,21],[4,21]]',null),
 pg_temp.m('Ana Un,Sans Fiche','ZZ7301,ZZ7399','A','[[21,1],[21,1]]','10:00 AM')));
select bcr_archive.store_day(pg_temp.t(),'2012-10-06',jsonb_build_array(
 pg_temp.m('Ana Un,Bo Deux,Cé Trois,Dé Autre','ZZ7301,ZZ7302,ZZ7303,ZZ7304','A','[[21,3],[21,4]]','9:00 AM'),
 pg_temp.m('Ana Un,Dé Cachée','ZZ7301,','A','[[21,3],[21,4]]','9:00 AM')));
select pg_temp.check_ok(bcr_archive.season_of('2018-08-31')=2017 and bcr_archive.season_of('2018-09-01')=2018 and bcr_archive.season_of('2019-08-31')=2018,'saisons');
create function pg_temp.h(o text default null,q text default null,k text default null,tog boolean default false,l int default 30) returns jsonb language sql as $$
 select public.bcr_head_to_head_v2(pg_temp.f('ZZ7301'),o,tog,l,0,q,k) $$;
select pg_temp.check_ok(pg_temp.h()->>'total'='2' and pg_temp.h()->'career'='{"matches":3,"wins":3}','sans filtre, bilan en simple');
select pg_temp.check_ok((select r->>'total'='1' and r#>>'{opponents,0,id_bcr}'=pg_temp.f('ZZ7302') and r#>>'{opponents,0,matches}'='1' from (select pg_temp.h(k=>'singles') r) x),'simple');
select pg_temp.check_ok((select r->>'total'='2' and r#>>'{opponents,0,matches}'='1' from (select pg_temp.h(k=>'doubles') r) x),'double');
select pg_temp.check_ok((select r->>'total'='1' and r#>>'{opponents,0,id_bcr}'=pg_temp.f('ZZ7303') from (select pg_temp.h(q=>'TROIS ce') r) x),'recherche sans accent, mots dans le désordre');
select pg_temp.check_ok(pg_temp.h(q=>'rois')->>'total'='0' and pg_temp.h(q=>'trois',k=>'singles')->>'total'='0' and pg_temp.h(q=>'cachee')->>'total'='0','début de mot, deux filtres, fiche cachée');
select pg_temp.check_ok(pg_temp.h(k=>'doubles',l=>1)->>'next_offset'='1' and pg_temp.h(k=>'singles',l=>1)->'next_offset'='null','suite selon le filtre');
select pg_temp.check_ok(pg_temp.h(q=>'a')->>'code'='invalid_input' and pg_temp.h(q=>'--')->>'code'='invalid_input' and pg_temp.h(k=>'mixed')->>'code'='invalid_input','refus');
insert into bcr_stats.seats_v1 select pg_temp.f('ZZ7301'),pg_temp.t(),'2011-02-12','off-'||(v->>'match'),'fictif','collecte',null,array[pg_temp.f('ZZ7302')],true,42,7,2,0,
  jsonb_build_array(pg_temp.f('ZZ7301'),pg_temp.f('ZZ7302')),'[[21,3],[21,4]]','A',1
 from jsonb_array_elements(pg_temp.h(pg_temp.f('ZZ7302'))->'matches') v where v->>'hour'='9:00 AM' and v->>'day'='2011-02-12';
create temp table d as select pg_temp.h(pg_temp.f('ZZ7302')) r,pg_temp.h(pg_temp.f('ZZ7302'),k=>'singles') s;
select pg_temp.check_ok((select r->'career'='{"matches":3,"wins":3}' and r->'opponent_career'='{"matches":1,"wins":0}' and r->'summary'=s->'summary' from d),'bilans du duel');
select pg_temp.check_ok((select jsonb_array_length(r->'matches')=4 and jsonb_array_length(s->'matches')=2 and not exists(select from jsonb_array_elements(s->'matches') v where jsonb_array_length(v#>'{sides,A}')<>1) from d),'matchs du duel en simple');
select pg_temp.check_ok((select count(*) filter(where (v->>'page')::boolean)=1 and count(*) filter(where not (v->>'page')::boolean)=3 and bool_and(not (v->>'page')::boolean or v->>'hour'='9:00 AM') from d,jsonb_array_elements(r->'matches') v),'page du match');
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_head_to_head_v2(text,text,boolean,integer,integer,text,text)','execute')
 and (select count(*)=1 from pg_proc where proname='bcr_head_to_head_v2'),'droits, une seule version');
-- Matchs récents, pas encore dans l'archive : un simple (Bo, défaite) et un double avec Cé contre Bo et la fiche cachée.
insert into bcr_sync.runs(src,url,state) values('ts','https://exemple.invalid/77','pending');
insert into bcr_sync.tournaments(batch,tid,title,organizer,city,date_raw,starts_on,ends_on,search_key) select max(id),'00000000-0000-4000-8000-000000000077','Récent fictif','Fictif','Laval','2026-12-26 - 2026-12-27','2026-12-26','2026-12-27','recent fictif' from bcr_sync.runs;
create function pg_temp.seat(p text,partner text,opp text[],won boolean,ro text[],side text,ref text) returns void language sql as $$
 insert into bcr_stats.seats_v1 values(p,'00000000-0000-4000-8000-000000000077','2026-12-27',ref,case when partner is null then 'SD A' else 'DX A' end,'collecte',partner,opp,won,42,7,2,0,to_jsonb(ro),'[[21,3],[21,4]]',side,1) $$;
select pg_temp.seat(pg_temp.f('ZZ7301'),null,array[pg_temp.f('ZZ7302')],false,array[pg_temp.f('ZZ7302'),pg_temp.f('ZZ7301')],'B','off-r1');
select pg_temp.seat(pg_temp.f('ZZ7302'),null,array[pg_temp.f('ZZ7301')],true,array[pg_temp.f('ZZ7302'),pg_temp.f('ZZ7301')],'A','off-r1');
select pg_temp.seat(pg_temp.f('ZZ7301'),pg_temp.f('ZZ7303'),array[pg_temp.f('ZZ7302'),pg_temp.f('ZZ7304')],true,array[pg_temp.f('ZZ7301'),pg_temp.f('ZZ7303'),pg_temp.f('ZZ7302'),pg_temp.f('ZZ7304')],'A','off-r2');
create temp table n as select public.bcr_history_v1(pg_temp.f('ZZ7301')) h,pg_temp.h() l,pg_temp.h(k=>'singles') s,pg_temp.h(tog=>true) t,pg_temp.h(pg_temp.f('ZZ7302')) d;
select pg_temp.check_ok((select h->>'recent'='true' and h->>'season'='2026' and h#>>'{seasons,0,tournaments}'='1' and jsonb_array_length(h->'seasons')=3 and jsonb_array_length(h->'matches')=2
  and h#>>'{matches,0,title}'='Récent fictif' and h#>>'{matches,0,match}'='r1' and h#>>'{matches,1,sides,B,1,hidden}'='true' and h::text !~ 'Cachée' from n),'fiche : matchs récents');
select pg_temp.check_ok((select l->>'recent'='true' and l->>'total'='2' and l#>'{opponents,0,singles}'='{"matches":2,"wins":1,"losses":1}' and l#>'{opponents,0,doubles}'='{"matches":2,"wins":1,"losses":1}'
  and l#>>'{opponents,0,last_day}'='2026-12-27' and l->'career'='{"matches":4,"wins":3}' and s#>>'{opponents,0,matches}'='2' from n),'liste : matchs récents');
select pg_temp.check_ok((select t->>'total'='2' and t#>>'{opponents,0,id_bcr}'=pg_temp.f('ZZ7303') from n),'partenaires récents');
select pg_temp.check_ok((select jsonb_array_length(d->'matches')=6 and d#>>'{matches,0,page}'='true' and d#>'{summary,singles}'='{"matches":2,"wins":1,"losses":1}' and d->'opponent_career'='{"matches":2,"wins":1}' and d->>'recent'='true' from n),'duel : matchs récents');
-- L'archive lit la même journée : rien ne compte deux fois.
insert into bcr_archive.tournaments(tid,title,city,starts_on,ends_on) values('00000000-0000-4000-8000-000000000077','Récent fictif','Laval','2026-12-26','2026-12-27');
select bcr_archive.store_day('00000000-0000-4000-8000-000000000077','2026-12-27',jsonb_build_array(pg_temp.m('Bo Deux,Ana Un','ZZ7302,ZZ7301','A','[[21,3],[21,4]]','9:00 AM')));
select pg_temp.check_ok(pg_temp.h()->'career'='{"matches":4,"wins":3}' and jsonb_array_length(pg_temp.h(pg_temp.f('ZZ7302'))->'matches')=5 and jsonb_array_length(public.bcr_history_v1(pg_temp.f('ZZ7301'))->'matches')=1,'pas de doublon une fois archivé');
rollback;
