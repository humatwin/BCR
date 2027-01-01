-- Suite 22, en une transaction annulée, après 22. Fonctionne sur le staging rempli : fiches fictives
-- isolées, les données réelles recalculées dans la transaction sont restaurées par l'annulation.
-- Jamais en production (pg_cron y est installé, la garde refuse).
-- Décrit l'état d'avant 69 (seuils fixes, divisions-v1). Après 69 : suite 69.
begin;
set local statement_timeout='120s';
do $$ begin
 if to_regclass('cron.job') is not null then raise exception 'Staging sans pg_cron requis'; end if;
 if exists(select from bcr_actif.registre where id_bcr like 'BCR-T22-%') then raise exception 'Fixtures 22 déjà présentes'; end if;
end $$;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Échec %',label; end if;
end $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-T22-'||i $$;
create function pg_temp.w(i int) returns date language sql immutable as $$ select date '2026-01-05'+7*(i-1) $$;

-- 1. Règle pure : montée immédiate, descente sous le seuil moins 25.
select pg_temp.check_ok(
  bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1399,null)=1
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1400,null)=2
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,2000,null)=6
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,2400,1)=6
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1540,3)=3
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1525,3)=3
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1524,3)=2
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1300,4)=1
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',25,1690,4)=4
  and bcr_stats.division_step_v1('{1400,1550,1700,1850,2000}',0,1549,3)=2
  and bcr_stats.board_pool_v1('WS')='singles' and bcr_stats.board_pool_v1('MD')='doubles'
  and bcr_stats.board_pool_v1('XD')='mixed' and bcr_stats.board_pool_v1('OM') is null,'règle de palier');

-- 2. Fiches et cotes fictives (cotes écrites directement : seule la couche des divisions est testée).
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur T22 '||i,'member|ZZ'||(922000+i) from generate_series(1,4) i;
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(4),false);
insert into bcr_stats.ratings_v2(player,pool,period_start,rating,rd,sigma,played,total) values
 -- 1 en simple : provisoire, Or, tampon, Argent, Platine (deux paliers), retour en Or.
 (pg_temp.pid(1),'singles',pg_temp.w(1),1700,200,0.06,10,10),
 (pg_temp.pid(1),'singles',pg_temp.w(2),1560,120,0.06,5,15),
 (pg_temp.pid(1),'singles',pg_temp.w(3),1540,110,0.06,2,17),
 (pg_temp.pid(1),'singles',pg_temp.w(4),1520,105,0.06,2,19),
 (pg_temp.pid(1),'singles',pg_temp.w(5),1710,100,0.06,2,21),
 (pg_temp.pid(1),'singles',pg_temp.w(6),1600,100,0.06,2,23),
 -- 1 en double : 14 matchs, aucune division.
 (pg_temp.pid(1),'doubles',pg_temp.w(6),1800,150,0.06,14,14),
 -- 2 en simple : arrondi à l'entier au seuil, puis maintien par le tampon.
 (pg_temp.pid(2),'singles',pg_temp.w(1),1399.6,120,0.06,15,15),
 (pg_temp.pid(2),'singles',pg_temp.w(2),1399.4,120,0.06,1,16),
 -- 3 en mixte, 4 (fiche masquée) en simple.
 (pg_temp.pid(3),'mixed',pg_temp.w(1),2050,90,0.06,20,20),
 (pg_temp.pid(4),'singles',pg_temp.w(1),1650,90,0.06,20,20);

-- Classement canadien de simple messieurs remplacé dans la transaction : 1 au premier rang, déjà premier la semaine passée.
delete from bcr_stats.rankings_v1 where board='MS';
insert into bcr_stats.rankings_v1(board,scope,area,age,rank,player,previous_rank,rating,rd,matches,last_week)
values ('MS','canada','','',1,pg_temp.pid(1),1,1600,100,23,pg_temp.w(6)),
       ('MS','canada','','',2,pg_temp.pid(2),null,1399.4,120,16,pg_temp.w(2));

select pg_temp.check_ok(bcr_stats.refresh_divisions_v1()>0,'actualisation');

-- 3. Divisions calculées.
select pg_temp.check_ok((select array_agg(tier order by period_start) from bcr_stats.divisions_v1
  where player=pg_temp.pid(1) and pool='singles')='{3,3,2,4,3}','suite de 1 en simple');
select pg_temp.check_ok(not exists(select from bcr_stats.divisions_v1 where player=pg_temp.pid(1) and pool='doubles'),'aucune division sous 15 matchs');
select pg_temp.check_ok((select array_agg(tier order by period_start) from bcr_stats.divisions_v1
  where player=pg_temp.pid(2))='{2,2}','arrondi et tampon');
select pg_temp.check_ok((select tier from bcr_stats.divisions_v1 where player=pg_temp.pid(3))=6,'Élite');

-- 4. Jalons tirés de la cote.
select pg_temp.check_ok((select array_agg(kind||':'||week||':'||coalesce(tier::text,'')||':'||coalesce(rating::text,'') order by week,kind)
  from bcr_stats.milestones_v1 where player=pg_temp.pid(1) and pool='singles' and version<>'rankings-v1')
  =array['division_first:'||pg_temp.w(2)||':3:1560','division_up:'||pg_temp.w(5)||':4:1710','personal_best:'||pg_temp.w(5)||'::1710'],
  'jalons de 1');
select pg_temp.check_ok(not exists(select from bcr_stats.milestones_v1 where player=pg_temp.pid(2) and kind='personal_best'),'pas de record sous le maximum');
-- Jalons de rang : première fois au premier rang, donc les quatre seuils, pour la semaine de référence.
select pg_temp.check_ok((select array_agg(kind order by kind) from bcr_stats.milestones_v1 where player=pg_temp.pid(1) and version='rankings-v1')
  ='{number_1,top_10,top_100,top_50}','jalons de rang');
select pg_temp.check_ok((select bool_and(week=date_trunc('week',(select as_of from bcr_stats.rankings_state_v1)::timestamp)::date and board='MS' and pool='singles')
  from bcr_stats.milestones_v1 where player=pg_temp.pid(1) and version='rankings-v1'),'semaine des jalons de rang');
select pg_temp.check_ok((select array_agg(kind order by kind) from bcr_stats.milestones_v1 where player=pg_temp.pid(2) and version='rankings-v1')
  ='{top_10,top_100,top_50}','entrée au deuxième rang');

-- 5. Rejeu identique : aucun doublon, dates d'inscription conservées.
create temp table before_replay as select * from bcr_stats.milestones_v1 where player like 'BCR-T22-%';
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok((select count(*) from bcr_stats.milestones_v1 where player like 'BCR-T22-%')=(select count(*) from before_replay)
  and not exists(select * from before_replay except select * from bcr_stats.milestones_v1),'rejeu idempotent');

-- 6. Correction tardive : la semaine 5 disparaît, les jalons qu'elle portait aussi, la promotion passe en semaine 6.
delete from bcr_stats.ratings_v2 where player=pg_temp.pid(1) and pool='singles' and period_start=pg_temp.w(5);
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok((select array_agg(tier order by period_start) from bcr_stats.divisions_v1
  where player=pg_temp.pid(1) and pool='singles')='{3,3,2,3}','suite corrigée');
select pg_temp.check_ok((select array_agg(kind||':'||week order by week,kind) from bcr_stats.milestones_v1
  where player=pg_temp.pid(1) and pool='singles' and version<>'rankings-v1')
  =array['division_first:'||pg_temp.w(2),'division_up:'||pg_temp.w(6),'personal_best:'||pg_temp.w(6)],'jalons corrigés');
select pg_temp.check_ok((select count(*) from bcr_stats.milestones_v1 where player=pg_temp.pid(1) and version='rankings-v1')=4,'jalons de rang conservés');

-- 7. Semaine suivante : 1 déjà premier, aucun nouveau jalon ; 2 entre au premier rang.
update bcr_stats.rankings_state_v1 set as_of=as_of+7;
update bcr_stats.rankings_v1 set rank=rank+1000 where board='MS';
update bcr_stats.rankings_v1 set rank=case player when pg_temp.pid(2) then 1 else 2 end,
  previous_rank=case player when pg_temp.pid(2) then 2 else 1 end where board='MS';
select bcr_stats.refresh_divisions_v1();
select pg_temp.check_ok((select count(*) from bcr_stats.milestones_v1 where player=pg_temp.pid(1) and version='rankings-v1')=4,'pas de jalon sans entrée');
select pg_temp.check_ok((select count(*) from bcr_stats.milestones_v1 where player=pg_temp.pid(2) and kind='number_1')=1
  and (select count(*) from bcr_stats.milestones_v1 where player=pg_temp.pid(2) and kind='top_10')=1,'entrée au premier rang');

-- 8. Lectures publiques, comme un invité.
select pg_temp.check_ok(not has_table_privilege('anon','bcr_stats.milestones_v1','select')
  and not has_table_privilege('anon','bcr_stats.divisions_v1','select')
  and not has_table_privilege('authenticated','bcr_stats.division_tiers','select')
  and not has_schema_privilege('anon','bcr_stats','usage'),'tables privées');
set local role anon;
select pg_temp.check_ok((select x->'division'->>'tier'='3' and x->'division'->'name'->>'fr'='Or'
    and (x->'division'->>'rating')::int=1600 and (x->'division'->>'demotion_below')::int=1525
    and x->'division'->'next'->'name'->>'en'='Platinum' and (x->'division'->'next'->>'points_to_go')::int=100
    and x->'division'->>'since'=pg_temp.w(6)::text and (x->>'matches_to_division')::int=0
  from jsonb_array_elements(public.bcr_profile_v1(pg_temp.pid(1))->'ratings') x where x->>'pool'='singles'),'profil : division');
select pg_temp.check_ok((select x->'division'='null'::jsonb and (x->>'matches_to_division')::int=1
  from jsonb_array_elements(public.bcr_profile_v1(pg_temp.pid(1))->'ratings') x where x->>'pool'='doubles'),'profil : provisoire');
select pg_temp.check_ok((select x->'division'->'next'='null'::jsonb and x->'division'->>'tier'='6'
  from jsonb_array_elements(public.bcr_profile_v1(pg_temp.pid(3))->'ratings') x),'profil : palier le plus haut');
select pg_temp.check_ok((select x->'division'->>'tier'='3' from jsonb_array_elements(public.bcr_ranking_position_v1(pg_temp.pid(1))->'pools') x
  where x->>'pool'='singles'),'position : division');
select pg_temp.check_ok((select x->'division'='null'::jsonb and (x->>'matches_to_division') is null
  from jsonb_array_elements(public.bcr_ranking_position_v1(pg_temp.pid(1))->'pools') x where x->>'pool'='mixed'),'position : sans cote');
select pg_temp.check_ok((select x->'division'->>'tier' from jsonb_array_elements(public.bcr_rankings_v1('MS')->'items') x
  where x->>'id_bcr'=pg_temp.pid(1))='3','classement : division');
select pg_temp.check_ok(public.bcr_profile_v1(pg_temp.pid(4))->>'ok'='false'
  and public.bcr_player_milestones_v1(pg_temp.pid(4))->>'code'='player_unavailable','fiche masquée');
select pg_temp.check_ok(public.bcr_player_milestones_v1(pg_temp.pid(1),'tennis')->>'code'='invalid_input'
  and public.bcr_player_milestones_v1(pg_temp.pid(1),null,0)->>'code'='invalid_input'
  and public.bcr_player_milestones_v1(null)->>'code'='invalid_input','jalons : refus');
select pg_temp.check_ok((select (m->>'total')::int=7 and jsonb_array_length(m->'items')=2 and (m->>'next_offset')::int=2
  and m->'items'->0->>'kind'='number_1' and m->'items'->0->'title'->>'fr'='N° 1 au Canada'
  from public.bcr_player_milestones_v1(pg_temp.pid(1),null,2) m),'jalons : page et ordre');
select pg_temp.check_ok((select m->'items'->0->'title'->>'en'='Promoted: Gold' and m->'items'->0->'division'->>'tier'='3'
  from public.bcr_player_milestones_v1(pg_temp.pid(1),'singles',1,4) m),'jalons : promotion');
select pg_temp.check_ok((select m->>'version'='divisions-v1' and jsonb_array_length(m->'tiers')=6
  and m->'tiers'->0->'min_rating'='null'::jsonb and (m->'tiers'->0->>'max_rating')::int=1399
  and m->'tiers'->5->'max_rating'='null'::jsonb and (m->'tiers'->5->'players'->>'singles')::int>=0
  and m->'tiers'->0->'players' ? 'singles' and not (m->'tiers'->0->'players' ? 'mixed')
  from public.bcr_divisions_v1('singles') m),'échelle des divisions');
select pg_temp.check_ok(public.bcr_divisions_v1('tennis')->>'code'='invalid_input','échelle : refus');
reset role;

-- 9. Le Général BCR n'a pas de division.
select pg_temp.check_ok(bcr_app.ranking_item(row('OM','canada','','',1,pg_temp.pid(1),null,1600,100,23,pg_temp.w(6))::bcr_stats.rankings_v1)
  ->'division'='null'::jsonb,'Général sans division');

-- 10. Renommer une division ne demande qu'une ligne : réponses et jalons suivent.
update bcr_stats.division_tiers set name_fr='Ambre',name_en='Amber' where version='divisions-v1' and tier=3;
select pg_temp.check_ok(bcr_app.division_card(pg_temp.pid(1),'singles')->'name'->>'fr'='Ambre'
  and public.bcr_player_milestones_v1(pg_temp.pid(1),'singles',1,4)->'items'->0->'title'->>'en'='Promoted: Amber','renommage');

-- 11. Paliers incohérents refusés (écart inférieur au tampon).
do $$ begin
  update bcr_stats.division_tiers set min_rating=1560 where version='divisions-v1' and tier=3;
  update bcr_stats.division_tiers set min_rating=1570 where version='divisions-v1' and tier=4;
  begin
    perform bcr_stats.refresh_divisions_v1();
    raise exception 'Échec garde des paliers';
  exception when sqlstate '55000' then null;
  end;
end $$;

select 'bcr_divisions_22 = OK' result;
rollback;
