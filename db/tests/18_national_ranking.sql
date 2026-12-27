-- En entier, sur staging vide seulement (une collecte Badminton Canada est tolérée), après 18. Aucun appel réseau : la lecture des pages est remplacée
-- dans la transaction par des pages d'essai de même structure que le site. Rien ne persiste.
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
    or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
    or exists(select from bcr_app.ranking_genders)
 then raise exception 'Staging vide et isolé requis'; end if;
end $$;
-- Une vraie collecte Badminton Canada peut être gardée sur staging (choix du propriétaire, 2026-12-15) :
-- elle est mise de côté dans la transaction et revient avec l'annulation finale.
delete from bcr_sync.national;
delete from bcr_sync.runs where src='bc';
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p18-'||i)::uuid $$;

-- 1. Pages d'essai. Une ligne : 12 cellules, comme sur le site.
create temp table pages(url text primary key, html text not null);
create temp table calls(n int generated always as identity, url text);
create function pg_temp.r(rk int, prev int, names text[], members text[], pts int, tn int, clubs text[], cells int default 12)
returns text language sql immutable as $$
 select '<tr'||case when cardinality(names)>1 then ' class="doubles"' else '' end||'>'
  ||'<td class="rank"><div style="">'||rk||'</div></td>'
  ||'<td class="rank_up"'||coalesce(' title="Previous rank: '||prev||'"','')||'>&nbsp;</td><td>&nbsp;</td>'
  ||'<td class="rank"><div style="">'||rk||'</div></td>'
  ||'<td class="rank_up"'||coalesce(' title="Previous rank: '||prev||'"','')||'>&nbsp;</td><td>&nbsp;</td>'
  ||'<td>'||(select string_agg('<p><a href="player.aspx?id=1&player='||o||'">'||n||'</a></p>','' order by o)
             from unnest(names) with ordinality t(n,o))||'</td>'
  ||'<td><a href="/player-profile/x" class="icon profile" title="Profile"></a></td>'
  ||'<td>'||coalesce(array_to_string(members,'<br/>'),'')||'</td>'
  ||'<td class="right rankingpoints">'||pts||'</td>'
  ||case when cells=12 then '<td class="right">'||tn||'</td>' else '' end
  ||'<td>'||coalesce((select string_agg('<a href="category.aspx?id=1&ogid=x">'||c||'</a>','<br/>') from unnest(clubs) c),'')||'</td></tr>'
$$;
create function pg_temp.page(caption text, pg int, pages int, total int, body text) returns text language sql immutable as $$
 select '<table class="ruler"><caption>'||caption||'</caption><thead><tr><th>Rank</th><th>Player</th><th>Member ID</th>'
  ||'<th>Points</th></tr></thead><tbody>'||body||'</tbody></table>'
  ||'<span class="page_caption">Page '||pg||' of '||pages||' - '||total||' results</span>'
$$;
create function pg_temp.url(cat int, ed int, pg int) returns text language sql immutable as $$
 select format('https://badmintoncanada.tournamentsoftware.com/ranking/category.aspx?id=%s&category=%s&C%sFOG=&p=%s&ps=100',ed,cat,cat,pg)
$$;
-- variant : base (édition 100), moves (101, mouvements), short (101, volume trop faible),
-- header, pagination, incomplete, cells (101, une anomalie dans la première page du simple messieurs), none (site muet).
create function pg_temp.load(ed int, wk text, variant text) returns void language plpgsql as $$
declare ms text:=''; n int:=case when variant='short' then 5 else 101 end; i int;
begin
 delete from pg_temp.pages;
 if variant='none' then return; end if;
 insert into pg_temp.pages values('https://badmintoncanada.tournamentsoftware.com/ranking/ranking.aspx?rid=22',
  '<select name="ctl00$dlPublication" id="dlPublication"><option value="90">40-2026</option>'
  ||'<option selected="selected" value="'||ed||'">'||wk||'</option></select>');
 -- Simple messieurs : 101 entrées sur deux pages. 1 Alex (fiche 1), 2 Chris Roy (numéro de la fiche 3 au nom
 -- différent), 3 Sam (fiche 2), 4 Dana (fiche 4 masquée), 5 et 6 ex aequo, puis des joueurs d'autres provinces.
 for i in 1..least(n,100)-(variant='incomplete')::int loop
  ms:=ms||case i
   when 1 then pg_temp.r(case when variant='moves' then 2 else 1 end,1,'{Alex Tremblay}','{QC7001}',9000,5,'{Club Québec}',
                case when variant='cells' then 11 else 12 end)
   when 2 then pg_temp.r(2,2,'{Chris Roy}','{QC7003}',8000,4,'{Club Québec}')
   when 3 then pg_temp.r(case when variant='moves' then 1 else 3 end,3,'{Sam Lee}','{ON7002}',7000,3,'{Ottawa Club}')
   when 4 then pg_temp.r(4,4,'{Dana Hidden}','{QC7004}',6000,3,'{}')
   when 6 then pg_temp.r(5,null,'{Joueur 6}','{AB8006}',5000,2,'{Club A}')
   else pg_temp.r(case when i=5 then 5 else i end,i,array['Joueur '||i],array['BC'||(8000+i)],5000-i,2,'{Club A}') end;
 end loop;
 insert into pg_temp.pages values
  (pg_temp.url(151,ed,1),pg_temp.page(case when variant='header' then 'Men singles' else 'Men''s singles' end,1,
     case when variant='pagination' then 3 when n>100 then 2 else 1 end,n,ms)),
  (pg_temp.url(152,ed,1),pg_temp.page('Women''s singles',1,1,2,
     pg_temp.r(1,1,'{"&#201;lo&#239;se Gagn&#233;"}','{QC7005}',4000,6,'{"Club &amp; Cie"}')
     ||pg_temp.r(2,null,'{Kim Park}','{BC9001}',3000,2,'{}'))),
  (pg_temp.url(153,ed,1),pg_temp.page('Men''s doubles',1,1,3,
     pg_temp.r(1,2,'{Alex Tremblay,Sam Lee}','{QC7001,ON7002}',6000,4,'{Club Québec,Ottawa Club}')
     ||pg_temp.r(2,1,'{Solo Player}','{QC7009}',5000,3,'{}')
     ||pg_temp.r(3,3,'{A B,C D}','{QC7001}',1000,1,'{}'))),
  (pg_temp.url(154,ed,1),pg_temp.page('Women''s doubles',1,1,1,
     pg_temp.r(1,1,'{Kim Park,Lee Wong}','{BC9001,BC9002}',2000,2,'{}'))),
  (pg_temp.url(155,ed,1),pg_temp.page('Mixed doubles',1,1,1,
     pg_temp.r(1,1,'{Alex Tremblay,"&#201;lo&#239;se Gagn&#233;"}','{QC7001,QC7005}',3000,3,'{}')));
 if n>100 then
  insert into pg_temp.pages values(pg_temp.url(151,ed,2),pg_temp.page('Men''s singles',2,2,n,
   pg_temp.r(101,null,'{Joueur 101}','{NS8101}',10,1,'{}')));
 end if;
end $$;
create or replace function bcr_sync.national_get(url text) returns text language plpgsql as $$
declare h text;
begin
 insert into pg_temp.calls(url) values(url);
 select html into h from pg_temp.pages p where p.url=national_get.url;
 if h is null then raise exception 'BC HTTP 404'; end if;
 return h;
end $$;

-- La seconde d'attente entre deux pages réelles n'a pas lieu d'être sur des pages d'essai.
do $$ declare d text:=pg_get_functiondef('bcr_sync.refresh_national()'::regprocedure); begin
 if position('pg_sleep(1)' in d)=0 then raise exception 'Pause entre deux pages absente'; end if;
 execute replace(d,'pg_sleep(1)','pg_sleep(0)');
end $$;

-- 2. Lecture des lignes.
select pg_temp.check_ok((select array_agg(x collate "C" order by x collate "C") from bcr_sync.national_rows(
   pg_temp.r(3,7,'{"Ana &#201;mond"}','{QC1}',12,4,'{Club 1,Club 2}')) r, unnest(array[r.rank::text,r.previous_rank::text,
   r.names[1],r.members[1],r.points::text,r.tournaments::text,array_to_string(r.clubs,'|')]) x)
  =array['12','3','4','7','Ana Émond','Club 1|Club 2','QC1'] collate "C",'ligne de simple');
select pg_temp.check_ok((select (r.names,r.members,r.previous_rank) from bcr_sync.national_rows(
   pg_temp.r(1,null,'{A B,C D}','{ON1,BC2}',5,1,'{}')) r) is not distinct from (array['A B','C D'],array['ON1','BC2'],null::int)
  and (select (r.names,r.members) from bcr_sync.national_rows(pg_temp.r(1,1,'{Solo}','{}',5,1,'{}')) r)
     =(array['Solo'],array[]::text[]),'lignes de double');
select pg_temp.check_ok((select count(*) from bcr_sync.national_rows('<tr><th>Member ID</th></tr>'))=0,'en-tête ignoré');
do $$ begin
 perform bcr_sync.national_rows(pg_temp.r(1,1,'{A}','{QC1}',5,1,'{}',11)); raise exception 'structure acceptée';
exception when raise_exception then if sqlerrm<>'BC row structure changed' then raise; end if; end $$;
do $$ begin
 perform bcr_sync.national_rows(pg_temp.r(1,1,'{A}','{"12345"}',5,1,'{}')); raise exception 'numéro accepté';
exception when raise_exception then if sqlerrm<>'BC row content changed' then raise; end if; end $$;

-- 3. Fiches BCR : 1 Alex, 2 Sam, 3 numéro de Chris Roy mais autre nom, 4 masquée, 5 Éloïse.
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values
 (pg_temp.pid(1),'Alex Tremblay','member|QC7001'),(pg_temp.pid(2),'Sam LEE','member|ON7002'),
 (pg_temp.pid(3),'Autre Nom','member|QC7003'),(pg_temp.pid(4),'Dana Hidden','member|QC7004'),
 (pg_temp.pid(5),'Eloise Gagne','member|QC7005');
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(4),false);

-- 4. Aucune édition publiée.
select pg_temp.check_ok(public.bcr_national_rankings_v1('MS') @> '{"ok":true,"total":0,"items":[]}'
  and public.bcr_national_rankings_v1('MS')->'edition'='null'
  and public.bcr_ranking_position_v1(pg_temp.pid(1))->'national'='[]','rien de publié');

-- 5. Première lecture complète : édition 100.
select pg_temp.load(100,'50-2026','base');
select set_config('bcr.r1',bcr_sync.refresh_national()::text,true);
select pg_temp.check_ok((select (state,n,version_id) from bcr_sync.runs where id=current_setting('bcr.r1')::bigint)
  =('published'::text,108,current_setting('bcr.r1')::bigint),'édition publiée');
select pg_temp.check_ok((select count(*) from pg_temp.calls)=7
  and (select count(*) from bcr_sync.national where board='MS')=101
  and (select max(pos) from bcr_sync.national where board='MS')=101
  and (select (rank,previous_rank,names) from bcr_sync.national where board='MS' and pos=6) is not distinct from (5,null::int,array['Joueur 6'])
  and (select names[2] from bcr_sync.national where board='XD')='Éloïse Gagné'
  and (select clubs from bcr_sync.national where board='WS' and pos=1)=array['Club & Cie'],'lignes enregistrées');

-- 6. Même édition : aucune catégorie n'est relue (l'appel à l'accueil est annulé avec le bloc) ; édition plus ancienne : refusée.
select set_config('bcr.r2',bcr_sync.refresh_national()::text,true);
select pg_temp.check_ok((select (state,n,version_id) from bcr_sync.runs where id=current_setting('bcr.r2')::bigint)
  =('unchanged'::text,108,current_setting('bcr.r1')::bigint) and (select count(*) from pg_temp.calls)=7,'édition inchangée');
select pg_temp.load(99,'49-2026','base');
select set_config('bcr.r3',bcr_sync.refresh_national()::text,true);
select pg_temp.check_ok((select (state,reason) from bcr_sync.runs where id=current_setting('bcr.r3')::bigint)
  =('rejected'::text,'P0001 BC edition older'::text) and bcr_app.national_current()=current_setting('bcr.r1')::bigint,'édition plus ancienne');

-- 7. Anomalies : la version publiée reste en place.
create function pg_temp.reject(variant text) returns text language plpgsql as $$
declare rid bigint;
begin
 perform pg_temp.load(101,'51-2026',variant);
 rid:=bcr_sync.refresh_national();
 if bcr_app.national_current()<>current_setting('bcr.r1')::bigint
   or exists(select from bcr_sync.national where batch=rid) then raise exception 'Échec version conservée %',variant; end if;
 return (select state||' '||reason from bcr_sync.runs where id=rid);
end $$;
select pg_temp.check_ok(pg_temp.reject('header')='rejected P0001 BC header changed','titre changé');
select pg_temp.check_ok(pg_temp.reject('pagination')='rejected P0001 BC pagination mismatch','pagination');
select pg_temp.check_ok(pg_temp.reject('incomplete')='rejected P0001 BC page incomplete','page incomplète');
select pg_temp.check_ok(pg_temp.reject('cells')='rejected P0001 BC row structure changed','structure de ligne');
select pg_temp.check_ok(pg_temp.reject('short')='rejected P0001 BC incomplete feed','volume trop faible');
select pg_temp.check_ok(pg_temp.reject('none')='rejected P0001 BC HTTP 404','site indisponible');

-- 8. Lecture publique (invité).
set local role anon;
select set_config('bcr.p',public.bcr_national_rankings_v1('MS',null,3)::text,true);
select pg_temp.check_ok(current_setting('bcr.p')::jsonb @> '{"ok":true,"source":"Badminton Canada","edition":100,
  "week":"50-2026","board":"MS","total":101,"next_offset":3}'
  and current_setting('bcr.p')::jsonb->'collected_at' is not null
  and current_setting('bcr.p')::jsonb->'items'->0 = jsonb_build_object('rank',1,'previous_rank',1,'movement','same',
    'points',9000,'tournaments',5,'clubs',jsonb_build_array('Club Québec'),
    'players',jsonb_build_array(jsonb_build_object('name','Alex Tremblay','province','QC','id_bcr',pg_temp.pid(1))))
  and current_setting('bcr.p')::jsonb->'items'->1->'players' = '[{"name":"Chris Roy","province":"QC","id_bcr":null}]'
  and current_setting('bcr.p')::jsonb->'items'->2->'players'->0->>'id_bcr'=pg_temp.pid(2)
  and position('QC7' in current_setting('bcr.p'))=0 and position('ON7' in current_setting('bcr.p'))=0,'première page, liens sûrs, aucun numéro de membre');
select pg_temp.check_ok(public.bcr_national_rankings_v1('MS',null,3,3,100)->'items'->0->'players'
    ='[{"name":"Dana Hidden","province":"QC","id_bcr":null}]'
  and public.bcr_national_rankings_v1('MS',null,3,3,100)->'items'->2 @> '{"rank":5,"movement":"new"}'
  and public.bcr_national_rankings_v1('MS',null,50,100,100) @> '{"total":101,"next_offset":null}'
  and jsonb_array_length(public.bcr_national_rankings_v1('MS',null,50,100,100)->'items')=1,'pages suivantes');
select pg_temp.check_ok(public.bcr_national_rankings_v1('MS','QC') @> '{"total":3}'
  and public.bcr_national_rankings_v1('MD','QC') @> '{"total":3}'
  and public.bcr_national_rankings_v1('MD','ON') @> '{"total":1}'
  and public.bcr_national_rankings_v1('WD','QC') @> '{"total":0,"items":[]}','filtre par province');
select pg_temp.check_ok(public.bcr_national_rankings_v1('MD')->'items' = jsonb_build_array(
   jsonb_build_object('rank',1,'previous_rank',2,'movement','up','points',6000,'tournaments',4,
     'clubs',jsonb_build_array('Club Québec','Ottawa Club'),'players',jsonb_build_array(
       jsonb_build_object('name','Alex Tremblay','province','QC','id_bcr',pg_temp.pid(1)),
       jsonb_build_object('name','Sam Lee','province','ON','id_bcr',pg_temp.pid(2)))),
   jsonb_build_object('rank',2,'previous_rank',1,'movement','down','points',5000,'tournaments',3,
     'clubs','[]'::jsonb,'players','[{"name":"Solo Player","province":"QC","id_bcr":null}]'::jsonb),
   jsonb_build_object('rank',3,'previous_rank',3,'movement','same','points',1000,'tournaments',1,
     'clubs','[]'::jsonb,'players','[{"name":"A B","province":null,"id_bcr":null},{"name":"C D","province":null,"id_bcr":null}]'::jsonb))
  and public.bcr_national_rankings_v1('WS')->'items'->0->'players'->0->>'id_bcr'=pg_temp.pid(5),'doubles et noms accentués');
select pg_temp.check_ok(public.bcr_national_rankings_v1('XX')->>'code'='invalid_input'
  and public.bcr_national_rankings_v1(null)->>'code'='invalid_input'
  and public.bcr_national_rankings_v1('MS','QB')->>'code'='invalid_input'
  and public.bcr_national_rankings_v1('MS',null,0)->>'code'='invalid_input'
  and public.bcr_national_rankings_v1('MS',null,101)->>'code'='invalid_input'
  and public.bcr_national_rankings_v1('MS',null,50,-1)->>'code'='invalid_input'
  and public.bcr_national_rankings_v1('MS',null,50,50)->>'code'='invalid_input'
  and public.bcr_national_rankings_v1('MS',null,50,50,99)->>'code'='conflict','entrées refusées');
select pg_temp.check_ok(public.bcr_ranking_position_v1(pg_temp.pid(1))->'national' = '[
   {"board":"MD","rank":1,"previous_rank":2,"movement":"up","points":6000,"week":"50-2026"},
   {"board":"MS","rank":1,"previous_rank":1,"movement":"same","points":9000,"week":"50-2026"},
   {"board":"XD","rank":1,"previous_rank":1,"movement":"same","points":3000,"week":"50-2026"}]'::jsonb
  and public.bcr_ranking_position_v1(pg_temp.pid(3))->'national'='[]'
  and public.bcr_ranking_position_v1(pg_temp.pid(5))->'national' @> '[{"board":"WS"},{"board":"XD"}]'
  and public.bcr_ranking_position_v1(pg_temp.pid(4))->>'code'='player_unavailable','ma position nationale');
reset role;

-- 9. Nouvelle édition : elle remplace la précédente ; une page demandée avec l'ancienne édition est refusée.
select pg_temp.load(101,'51-2026','moves');
select set_config('bcr.r4',bcr_sync.refresh_national()::text,true);
select pg_temp.check_ok((select state from bcr_sync.runs where id=current_setting('bcr.r4')::bigint)='published','édition 101 publiée');
set local role authenticated;
select pg_temp.check_ok(public.bcr_national_rankings_v1('MS',null,3) @> '{"edition":101,"week":"51-2026"}'
  and public.bcr_national_rankings_v1('MS',null,3)->'items'->0 @> '{"rank":2,"movement":"down"}'
  and public.bcr_national_rankings_v1('MS',null,3)->'items'->2 @> '{"rank":1,"movement":"up"}'
  and public.bcr_national_rankings_v1('MS',null,3,3,100)->>'code'='conflict'
  and public.bcr_ranking_position_v1(pg_temp.pid(2))->'national' @> '[{"board":"MS","rank":1,"week":"51-2026"}]','édition suivante');
reset role;

-- 10. Privilèges.
select pg_temp.check_ok(has_function_privilege('anon','public.bcr_national_rankings_v1(text,text,integer,integer,integer)','execute')
  and has_function_privilege('authenticated','public.bcr_national_rankings_v1(text,text,integer,integer,integer)','execute')
  and has_function_privilege('anon','public.bcr_ranking_position_v1(text)','execute')
  and not has_function_privilege('anon','bcr_sync.refresh_national()','execute')
  and not has_function_privilege('authenticated','bcr_sync.refresh_national()','execute')
  and not has_function_privilege('authenticated','bcr_sync.national_rows(text)','execute')
  and not has_function_privilege('anon','bcr_app.national_players(bcr_sync.national)','execute')
  and not has_function_privilege('anon','bcr_app.national_positions(text)','execute')
  and not has_table_privilege('anon','bcr_sync.national','select')
  and not has_table_privilege('authenticated','bcr_sync.national','select'),'droits');
select pg_temp.check_ok((select relrowsecurity from pg_class where oid='bcr_sync.national'::regclass)
  and (select prosecdef and 'search_path=pg_catalog'=any(proconfig) from pg_proc
       where oid='public.bcr_national_rankings_v1(text,text,integer,integer,integer)'::regprocedure),'RLS et fonction sécurisée');
select 'OK' as bcr_national_18;
rollback;
