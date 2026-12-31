-- Suite 73, en une transaction annulée, après 73. Noms fictifs.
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
create temp table h as select public.bcr_history_v1(pg_temp.f('ZZ7301')) r;
select pg_temp.check_ok((select r->>'ok'='true' and r->'season'='2012' and jsonb_array_length(r->'seasons')=2 and jsonb_array_length(r->'matches')=2 from h),'dernière saison par défaut');
create temp table a as select v from jsonb_array_elements(public.bcr_history_v1(pg_temp.f('ZZ7301'),2010)->'matches') v;
select pg_temp.check_ok((select count(*)=4 from a),'saison choisie');
select pg_temp.check_ok((select v->>'title'='Open fictif' and v->>'city'='Regina' and v->>'hour'='9:00 AM' and v->>'day_exact'='true' and v->>'place'='20m | Gym - 2' and v->>'round'='Round 1'
  and v->'games'='[[21,3],[21,4]]' and v->>'won'='true' and v#>>'{sides,A,0,mark}'='[1]' and v#>>'{sides,B,0,id_bcr}'=pg_temp.f('ZZ7302') from a where v->>'hour'='9:00 AM'),'tous les champs');
select pg_temp.check_ok((select v->>'day_exact'='false' and v->'hour'='null' and v#>>'{sides,B,1,hidden}'='true' and v#>'{sides,B,1,name}'='null' from a where v->>'discipline'='DX A'),'jour non publié, fiche cachée');
select pg_temp.check_ok((select v#>>'{sides,B,0,name}'='Sans Fiche' and v#>'{sides,B,0,id_bcr}'='null' and not (v#>'{sides,B,0}') ? 'hidden' from a where v->>'hour'='10:00 AM'),'personne sans fiche');
-- La fiche cachée ne ressort ni sous un autre nom du même numéro, ni sans numéro.
select pg_temp.check_ok(not exists(select from h where r::text ~ 'Dé (Autre|Cachée)') and public.bcr_history_v1(pg_temp.f('ZZ7304'))->>'code'='unavailable','fiche cachée partout');
create temp table d as select public.bcr_head_to_head_v2(pg_temp.f('ZZ7301'),pg_temp.f('ZZ7302')) r;
select pg_temp.check_ok((select r->'summary'='{"singles":{"matches":1,"wins":1,"losses":0},"doubles":{"matches":1,"wins":0,"losses":1},"together":{"matches":1,"wins":1,"losses":0}}' and jsonb_array_length(r->'matches')=4 from d),'duel : simple, double, ensemble, forfait montré sans compter');
create temp table o as select public.bcr_head_to_head_v2(pg_temp.f('ZZ7301')) r;
select pg_temp.check_ok((select r->>'total'='2' and r#>>'{opponents,0,id_bcr}'=pg_temp.f('ZZ7302') and r#>'{opponents,0,singles}'='{"matches":1,"wins":1,"losses":0}' and r#>'{opponents,0,doubles}'='{"matches":1,"wins":0,"losses":1}'
  and r#>>'{opponents,1,id_bcr}'=pg_temp.f('ZZ7303') from o),'adversaires');
select pg_temp.check_ok((select r->>'total'='2' from (select public.bcr_head_to_head_v2(pg_temp.f('ZZ7301'),null,true) r) x),'partenaires');
select pg_temp.check_ok((select jsonb_array_length(r->'opponents')=1 and r->>'next_offset'='1' from (select public.bcr_head_to_head_v2(pg_temp.f('ZZ7301'),null,false,1,0) r) x),'pagination');
select pg_temp.check_ok(public.bcr_head_to_head_v2(pg_temp.f('ZZ7301'),pg_temp.f('ZZ7301'))->>'code'='invalid_input' and public.bcr_head_to_head_v2(pg_temp.f('ZZ7301'),pg_temp.f('ZZ7304'))->>'code'='unavailable' and public.bcr_history_v1(null)->>'code'='invalid_input','refus');
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_history_v1(text,integer)','execute') and not has_function_privilege('anon','bcr_archive.match_cards(int[],int[],int[])','execute') and not has_schema_privilege('anon','bcr_archive','usage'),'droits');
rollback;
