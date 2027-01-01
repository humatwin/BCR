-- Suite 71, en une transaction annulée, après 70, 71 et historique.sql. Pages et noms fictifs, aucun réseau.
begin;
create function pg_temp.check_ok(ok boolean,label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'Échec %',label; end if; end $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select '00000000-0000-4000-8000-000000000071'::uuid $$;
create function pg_temp.item(k text) returns bigint language sql as $$ select max(id) from bcr_archive.queue where kind=k $$;
create temp table avant as select count(*) n from bcr_archive.queue;
select pg_temp.check_ok(bcr_archive.plan('2001-01-01','2001-01-10')=2 and bcr_archive.plan('2001-01-01','2001-01-10')=0,'semaines, une seule fois');
select pg_temp.check_ok((select array_agg(span order by day) from bcr_archive.queue where kind='search' and day between '2001-01-01' and '2001-01-10')='{7,3}','longueur des semaines');
do $$ begin perform bcr_archive.plan(current_date-10,current_date); raise exception 'Échec semaine en cours'; exception when invalid_parameter_value then null; end $$;
-- Recherche : un tournoi d'une autre province et un tournoi annulé.
create function pg_temp.carte(t uuid,titre text) returns text language sql as $$ select '<div class="media__wrapper"><a href="/sport/tournament?id='||t||'" title="'||titre||'" class="media__link"></a><i class="icon-marker"></i><span class="nav-link__value">Club | Regina</span><time datetime="2001-01-06"><time datetime="2001-01-07">' $$;
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('search'),200,pg_temp.carte(pg_temp.t(),'Open SK')||pg_temp.carte('00000000-0000-4000-8000-0000000000ff','Open CANCELLED'))=2,'recherche');
select pg_temp.check_ok((select city='Regina' and ends_on='2001-01-07' from bcr_archive.tournaments where tid=pg_temp.t())
  and (select count(*) from bcr_archive.queue where kind='index' and tid in(pg_temp.t(),'00000000-0000-4000-8000-0000000000ff'))=1,'tournoi gardé, annulé non lu');
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('search')-1,200,(select string_agg(pg_temp.carte(('00000000-0000-4000-9000-'||lpad(g::text,12,'0'))::uuid,'Annulé '||g),'') from generate_series(1,50) g))=50,'semaine pleine');
select pg_temp.check_ok((select count(*) from bcr_archive.queue where kind='search' and span=1 and day<'2002-01-01')=7,'semaine pleine redécoupée');
select pg_temp.check_ok(bcr_archive.apply(pg_temp.item('index'),200,'/tournament/'||pg_temp.t()||'/matches/20010106 /tournament/'||pg_temp.t()||'/matches/20010107')=2,'journées');
do $$ begin perform bcr_archive.apply(pg_temp.item('day'),200,'autre page'); raise exception 'Échec page étrangère'; exception when raise_exception then if sqlerrm not like 'page ou date%' then raise; end if; end $$;
do $$ begin perform bcr_archive.apply(pg_temp.item('day'),500,'x'); raise exception 'Échec statut'; exception when raise_exception then if sqlerrm<>'HTTP 500' then raise; end if; end $$;
-- Fiches et duels. Deux orthographes de casse différente pour la même personne ; un homonyme sous un autre numéro ; un autre nom sous le même numéro.
insert into bcr_actif.registre(nom,cle_interne) values('Ana Un','member|ZZ7101'),('Bo Deux','member|ZZ7102'),('Cé Trois','member|ZZ7103');
create function pg_temp.f(n text) returns text language sql as $$ select id_bcr from bcr_actif.registre where cle_interne='member|'||n $$;
create function pg_temp.m(noms text,mem text,g text) returns jsonb language sql as $$ select jsonb_build_object('bloc','9:00 AM','lieu',null,'noms',string_to_array(noms,','),'membres',string_to_array(mem,','),'tour','Round 1','tableau','T','score','[[21,3],[21,4]]'::jsonb,'gagnant',g,'special',false) $$;
select bcr_archive.store_day(pg_temp.t(),'2001-01-06',jsonb_build_array(
  pg_temp.m('ANA UN [1],Bo Deux','ZZ7101,ZZ7102','B'),pg_temp.m('Ana Un,Cé Trois,Bo Deux,Dé','ZZ7101,ZZ7103,ZZ7102,ZZ7104','A'),
  pg_temp.m('Bo Deux,Ana Un,X,Y','ZZ7102,ZZ7101,ZZ7105,ZZ7106','B'),pg_temp.m('Ana Un,Bo Deux','ZZ7199,ZZ7102','A'),pg_temp.m('Autre Nom,Bo Deux','ZZ7101,ZZ7102','A')));
select pg_temp.check_ok((select count(*)=3 and count(*) filter(where won)=1 from bcr_archive.profile_matches(pg_temp.f('ZZ7101'))),'matchs d''une fiche, homonyme et autre nom exclus');
select pg_temp.check_ok((select count(*)=5 from bcr_archive.profile_matches(pg_temp.f('ZZ7102'))),'tous les matchs de l''adversaire');
select pg_temp.check_ok((select count(*)=3 and count(*) filter(where not together)=2 and count(*) filter(where not together and won)=1 and count(*) filter(where cardinality(people)=4)=2
  from bcr_archive.duel(pg_temp.f('ZZ7101'),pg_temp.f('ZZ7102'))),'duel simple et double, partenaires à part');
select pg_temp.check_ok((select count(*) filter(where won)=1 from bcr_archive.duel(pg_temp.f('ZZ7102'),pg_temp.f('ZZ7101')) where not together),'duel inversé');
-- Un refus bloque la file : aucune page n'est demandée.
update bcr_archive.queue set state='blocked' where id=pg_temp.item('day');
select pg_temp.check_ok(bcr_archive.step(1)->>'blocked'='true','file bloquée');
select pg_temp.check_ok(not has_table_privilege('anon','bcr_archive.queue','select') and not has_table_privilege('service_role','bcr_archive.tournaments','select')
  and not has_function_privilege('authenticated','bcr_archive.step(int,int)','execute') and not has_function_privilege('anon','bcr_archive.duel(text,text)','execute'),'privé');
rollback;
