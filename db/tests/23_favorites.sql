-- En entier, en une transaction annulée. N'exige pas un staging vide : les comptes réels et les données
-- sportives ne sont pas modifiés. Comptes, fiches, tournois, matchs et favoris de test sont fictifs et
-- disparaissent au ROLLBACK. Exige l'absence de favori (aucun n'existe avant l'ouverture).
begin;
set local statement_timeout='60s';
do $$ begin
 if to_regclass('bcr_app.favorite_requests') is null then raise exception 'Migration 23 requise'; end if;
 if exists(select from auth.users where id=any(array(select md5('bcr-23-'||i)::uuid from generate_series(1,7) i)))
    or exists(select from bcr_app.favorites)
    or exists(select from bcr_actif.registre where cle_interne like 'member|ZZ9923%')
    or not exists(select from bcr_sync.runs)
 then raise exception 'Aucun favori ni compte de test 23 requis'; end if;
end $$;
create temporary table failures(n serial,label text);
grant select,insert on failures to authenticated,service_role,anon;
grant usage on sequence failures_n_seq to authenticated,service_role,anon;
create function pg_temp.check_ok(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is not true then insert into pg_temp.failures(label) values(label); end if;
end $$;
create function pg_temp.u(i int) returns uuid language sql immutable as $$ select md5('bcr-23-'||i)::uuid $$;
create function pg_temp.pid(i int) returns text language sql immutable as $$ select 'BCR-'||md5('p23-'||i)::uuid $$;
create function pg_temp.tid(i int) returns uuid language sql immutable as $$ select md5('t23-'||i)::uuid $$;
create function pg_temp.today() returns date language sql stable as $$
  select (statement_timestamp() at time zone 'America/Toronto')::date $$;
create function pg_temp.login(i int) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.u(i),'role','authenticated','aal','aal2',
   'session_id',pg_temp.u(i+100))::text,true);
end $$;
create function pg_temp.guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims','{"role":"anon"}',true); end $$;
create function pg_temp.ids(j jsonb) returns text language sql immutable as $$
  select string_agg(x->>'id',',' order by o) from jsonb_array_elements(j->'items') with ordinality t(x,o) $$;

-- Comptes : 1 administrateur, 2 athlète titulaire de la fiche 1, 3 parent (tutelle de la fiche 8, suspendue),
-- 4 entraîneur, 5 athlète mineur (fiche amateur 9), 6 suspendu, 7 sans inscription BCR.
insert into auth.users(id,email,email_confirmed_at,is_anonymous)
  select pg_temp.u(i),'bcr23-'||i||'@example.invalid',now(),false from generate_series(1,7) i;
insert into auth.sessions(id,user_id,created_at,updated_at)
  select pg_temp.u(i+100),pg_temp.u(i),now(),now() from generate_series(1,7) i;
insert into bcr_app.users(user_id) select pg_temp.u(i) from generate_series(1,7) i;
insert into bcr_app.account_settings(user_id,locale,age_band)
  select pg_temp.u(i),'fr',case when i=5 then 'minor' else 'adult' end from generate_series(1,6) i;
insert into bcr_app.user_roles(user_id,role) values(pg_temp.u(1),'admin'),(pg_temp.u(2),'athlete'),
  (pg_temp.u(3),'parent'),(pg_temp.u(4),'coach'),(pg_temp.u(5),'athlete'),(pg_temp.u(6),'athlete');
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(i),'Joueur Vingttrois '||chr(64+i),'member|ZZ9923'||lpad(i::text,2,'0')
  from (select generate_series(1,8) union all select generate_series(10,14)) g(i);
insert into bcr_actif.registre(id_bcr,nom,cle_interne) values(pg_temp.pid(9),'Amateur Vingttrois','amateur|'||pg_temp.u(5));
insert into bcr_app.amateur_profiles(user_id,id_bcr) values(pg_temp.u(5),pg_temp.pid(9));
insert into bcr_app.profile_details(id_bcr,author_id,fields)
  values(pg_temp.pid(9),pg_temp.u(5),'{"club":"Club privé","bio":"Mineur"}');
-- Tutelle vérifiée de la fiche 8.
with v as (insert into bcr_app.identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
  values(pg_temp.u(3),pg_temp.pid(8),'guardian','manual','test-23',pg_temp.u(1)) returning verification_id)
insert into bcr_app.guardians(user_id,id_bcr,verification_id) select pg_temp.u(3),pg_temp.pid(8),verification_id from v;
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(8),false);

set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_claim_profile_v1('Joueur Vingttrois A','ZZ992301')->>'status'='linked','titulaire fiche 1');
reset role;
insert into bcr_app.profile_details(id_bcr,author_id,fields)
  values(pg_temp.pid(1),pg_temp.u(2),'{"club":"Club Test","city":"Sherbrooke","province":"QC","bio":"Bio"}');
update bcr_app.account_settings set blocked_at=now() where user_id=pg_temp.u(6);

-- Tournois relatifs à aujourd'hui (Montréal). T1 joué par la fiche 1, T2 par six favoris, T3 ancien,
-- T4 sans favori visible, T5 fini il y a 15 jours (hors priorité), T6 fini il y a 14 jours (limite incluse).
insert into bcr_sync.tournaments(batch,tid,title,date_raw,starts_on,ends_on)
  select (select max(id) from bcr_sync.runs),pg_temp.tid(i),'ZZT23 '||n,'test',pg_temp.today()+s,pg_temp.today()+e
  from (values (1,'Un',-3,-2),(2,'Deux',-10,-9),(3,'Trois',-40,-39),(4,'Quatre',-1,0),(5,'Cinq',-16,-15),(6,'Six',-15,-14)) t(i,n,s,e);
insert into bcr_actif.participations(tournoi,jour,rencontre,cote,place,id_bcr,nom,cle_locale,methode,nature)
  select pg_temp.tid(t),pg_temp.today()+d,'R23-'||p,'A',1,pg_temp.pid(p),'x','x','test','résultat'
  from (values (1,1,-2),(2,2,-9),(2,10,-9),(2,11,-9),(2,12,-9),(2,13,-9),(2,14,-9),(3,2,-39),(4,7,0),(5,3,-15),(6,3,-14)) v(t,p,d);
-- Bilan de la fiche 1 : une victoire et une défaite dans l'année, une victoire plus ancienne.
insert into bcr_stats.seats_v1(player,tournoi,jour,rencontre,discipline,origine,partner,opponents,won,pf,pa,gf,ga,
    roster,games,side,position_in_side)
  select pg_temp.pid(1),pg_temp.tid(1),pg_temp.today()+d,'S23-'||d,'SM','collecte',null,array[pg_temp.pid(2)],w,
    42,30,2,0,jsonb_build_array(pg_temp.pid(1),pg_temp.pid(2)),'[[21,15],[21,15]]','A',1
  from (values (-2,true),(-30,false),(-400,true)) v(d,w);

-- 1. Droits.
select pg_temp.check_ok(not has_function_privilege('anon','public.bcr_favorite_set_v1(text,boolean)','execute')
  and not has_function_privilege('anon','public.bcr_favorites_v1(integer,integer)','execute')
  and not has_function_privilege('anon','public.bcr_favorite_state_v1(text[])','execute')
  and has_function_privilege('anon','public.bcr_find_events_v2(text,integer,integer)','execute')
  and has_function_privilege('anon','public.bcr_profile_card_v1(text)','execute'),'droits invités');
select pg_temp.check_ok(not has_table_privilege(r,'bcr_app.favorites','select')
  and not has_table_privilege(r,'bcr_app.favorite_requests','select'),'tables fermées '||r)
  from unnest(array['anon','authenticated','service_role']) r;
select pg_temp.check_ok((select relrowsecurity from pg_class where oid='bcr_app.favorite_requests'::regclass),'RLS');

-- 2. Sessions refusées.
set local role authenticated;
select pg_temp.guest();
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'code'='session_required','sans session');
select pg_temp.login(7);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'code'='onboarding_required','sans inscription');
select pg_temp.check_ok(public.bcr_favorites_v1()->>'code'='onboarding_required','liste sans inscription');
select pg_temp.login(6);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'code'='session_required','compte suspendu');

-- 3. Ajouts et refus.
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2)) @> '{"ok":true,"favorite":true,"count":1,"limit":500}','ajout sans réglage public');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2)) @> '{"ok":true,"count":1}','répétition');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(1))->>'code'='own_profile','propre fiche');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(8))->>'code'='unavailable','fiche suspendue');
select pg_temp.check_ok(public.bcr_favorite_set_v1('BCR-inconnu')->>'code'='unavailable','fiche inconnue');
select pg_temp.check_ok(public.bcr_favorite_set_v1(null)->>'code'='invalid_input','fiche nulle');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2),null)->>'code'='invalid_input','état nul');
select pg_temp.check_ok(public.bcr_favorite_set_v1(repeat('x',61))->>'code'='invalid_input','fiche trop longue');
select pg_temp.check_ok(bool_and((public.bcr_favorite_set_v1(pg_temp.pid(i))->>'ok')::boolean),'six autres favoris')
  from (select unnest(array[3,7,10,11,12,13,14]) i) x;
reset role;
insert into bcr_app.player_settings(id_bcr,is_public) values(pg_temp.pid(7),false);
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(public.bcr_favorites_v1() @> '{"ok":true,"total":7,"limit":500}','fiche suspendue masquée');
select pg_temp.check_ok((select string_agg(x->>'id_bcr',',' order by o) from jsonb_array_elements(public.bcr_favorites_v1()->'items')
  with ordinality t(x,o))=(select string_agg(pg_temp.pid(i),',' order by o) from unnest(array[2,3,10,11,12,13,14]) with ordinality t(i,o)),
  'ordre alphabétique');
select pg_temp.check_ok(public.bcr_favorites_v1(2,1)->'items'->0->>'id_bcr'=pg_temp.pid(3)
  and jsonb_array_length(public.bcr_favorites_v1(2,1)->'items')=2,'pagination');
select pg_temp.check_ok(public.bcr_favorites_v1()->'items'->0 ?& array['id_bcr','name','kind','avatar','since']
  and not (public.bcr_favorites_v1()::text ~ 'ZZ9923'),'champs sans numéro');
select pg_temp.check_ok(public.bcr_favorites_v1(0)->>'code'='invalid_input','limite refusée');
select pg_temp.check_ok(public.bcr_favorite_state_v1(array[pg_temp.pid(2),pg_temp.pid(7),pg_temp.pid(1),pg_temp.pid(9)])
  ->'favorites'=jsonb_build_array(pg_temp.pid(2)),'état des étoiles');
select pg_temp.check_ok(public.bcr_favorite_state_v1('{}')->>'code'='invalid_input','état vide');
select pg_temp.check_ok(public.bcr_favorite_state_v1(array(select pg_temp.pid(i) from generate_series(1,51) i))->>'code'
  ='invalid_input','état trop long');

-- 4. Rôles : parent (fiche sous tutelle même suspendue), entraîneur, mineur.
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(8))->>'ok'='true','parent : fiche sous tutelle');
select pg_temp.check_ok(public.bcr_favorites_v1() @> '{"total":0}' and public.bcr_favorite_state_v1(array[pg_temp.pid(8)])
  ->'favorites'=jsonb_build_array(pg_temp.pid(8)),'tutelle : étoile sans entrée dans le répertoire');
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'ok'='true','entraîneur');
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'ok'='true','mineur');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(9))->>'code'='own_profile','propre fiche amateur');
reset role;
select pg_temp.check_ok(not exists(select from bcr_app.guardians where user_id in (pg_temp.u(4),pg_temp.u(5))),'aucun droit créé');

-- 5. Plafond de 500 et débit.
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
  select pg_temp.pid(1000+i),'Plafond '||i,'member|ZZ9923P'||i from generate_series(1,499) i;
insert into bcr_app.favorites(user_id,id_bcr) select pg_temp.u(4),pg_temp.pid(1000+i) from generate_series(1,499) i;
set local role authenticated;
select pg_temp.login(4);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(3))->>'code'='favorites_full','plafond atteint');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2)) @> '{"ok":true,"count":500}','favori existant au plafond');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(1001),false) @> '{"ok":true,"favorite":false,"count":499}','retrait au plafond');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(3)) @> '{"ok":true,"count":500}','ajout après retrait');
reset role;
update bcr_app.favorite_requests set calls=60,since=clock_timestamp() where user_id=pg_temp.u(3);
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'code'='rate_limited','61e écriture refusée');
select pg_temp.check_ok(public.bcr_favorites_v1()->>'ok'='true','lecture non limitée');
reset role;
update bcr_app.favorite_requests set since=clock_timestamp()-interval '61 seconds' where user_id=pg_temp.u(3);
set local role authenticated;
select pg_temp.login(3);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2))->>'ok'='true','débit rétabli après une minute');

-- 6. Tournois.
select pg_temp.guest();
set local role anon;
select pg_temp.check_ok(pg_temp.ids(public.bcr_find_events_v2('ZZT23'))=(select string_agg(pg_temp.tid(i)::text,',' order by o)
  from unnest(array[4,1,2,6,5,3]) with ordinality t(i,o)),'invité : ordre par date');
select pg_temp.check_ok(not exists(select from jsonb_array_elements(public.bcr_find_events_v2('ZZT23')->'items') x
  where x->>'relation' is not null or x->>'favorites_count'<>'0'),'invité : aucune relation');
select pg_temp.check_ok(pg_temp.ids(public.bcr_find_events_v2('ZZT23'))=(select string_agg(x->>'id',',' order by o)
  from jsonb_array_elements(public.bcr_find_events_v1('ZZT23')->'items') with ordinality t(x,o)),'invité : même ordre que v1');
select pg_temp.check_ok(public.bcr_find_events_v2('Z')->>'code'='invalid_input'
  and public.bcr_find_events_v2(null,0)->>'code'='invalid_input'
  and public.bcr_find_events_v2(null,10,-1)->>'code'='invalid_input','paramètres refusés');
reset role;
set local role authenticated;
select pg_temp.login(2);
select pg_temp.check_ok(pg_temp.ids(public.bcr_find_events_v2('ZZT23'))=(select string_agg(pg_temp.tid(i)::text,',' order by o)
  from unnest(array[1,2,6,4,5,3]) with ordinality t(i,o)),'les miens, puis les favoris, puis les autres');
select pg_temp.check_ok((select string_agg(coalesce(x->>'relation','-'),',' order by o)
  from jsonb_array_elements(public.bcr_find_events_v2('ZZT23')->'items') with ordinality t(x,o))
  ='mine,favorite,favorite,-,-,-','relations');
select pg_temp.check_ok((select x->>'favorites_count'='6' and jsonb_array_length(x->'favorites')=5
    and x->'favorites'->0->>'id_bcr'=pg_temp.pid(2)
  from jsonb_array_elements(public.bcr_find_events_v2('ZZT23')->'items') x where x->>'id'=pg_temp.tid(2)::text),'six favoris, cinq noms');
select pg_temp.check_ok((select x->>'favorites_count'='1' and x->>'relation' is null
  from jsonb_array_elements(public.bcr_find_events_v2('ZZT23')->'items') x where x->>'id'=pg_temp.tid(3)::text),'ancien : mention sans priorité');
select pg_temp.check_ok((select x->>'favorites_count'='0'
  from jsonb_array_elements(public.bcr_find_events_v2('ZZT23')->'items') x where x->>'id'=pg_temp.tid(4)::text),'favori suspendu ignoré');
select pg_temp.check_ok((select x->>'favorites_count'='0'
  from jsonb_array_elements(public.bcr_find_events_v2('ZZT23')->'items') x where x->>'id'=pg_temp.tid(1)::text),'sa propre fiche hors favoris');
select pg_temp.check_ok(pg_temp.ids(public.bcr_find_events_v2('ZZT23',2,1))=pg_temp.tid(2)||','||pg_temp.tid(6),'pagination priorisée');
select pg_temp.check_ok(public.bcr_find_events_v2('zzt23 deux')->'items'->0->>'id'=pg_temp.tid(2)::text
  and jsonb_array_length(public.bcr_find_events_v2('zzt23 deux')->'items')=1,'recherche');
select pg_temp.check_ok(public.bcr_find_events_v2('ZZT23')->>'priority_days'='14','fenêtre annoncée');
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(7),false)->>'favorite'='false','retrait d''une fiche suspendue');
-- Sans favori, l'ordre redevient celui de v1 sauf ses propres tournois.
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_favorite_set_v1(pg_temp.pid(2),false)->>'favorite'='false','retrait mineur');
select pg_temp.check_ok(pg_temp.ids(public.bcr_find_events_v2('ZZT23'))=(select string_agg(pg_temp.tid(i)::text,',' order by o)
  from unnest(array[4,1,2,6,5,3]) with ordinality t(i,o)),'sans favori : ordre par date');

-- 7. Carte de partage.
select pg_temp.guest();
reset role;
set local role anon;
select pg_temp.check_ok(public.bcr_profile_card_v1(pg_temp.pid(1)) @> jsonb_build_object('ok',true,'id_bcr',pg_temp.pid(1),
  'name','Joueur Vingttrois A','kind','competition','club','Club Test','city','Sherbrooke','province','QC',
  'season',jsonb_build_object('matches',2,'wins',1,'losses',1)),'carte publique');
select pg_temp.check_ok(public.bcr_profile_card_v1(pg_temp.pid(1)) ?& array['avatar','ratings','rankings','national','snapshot','season']
  and jsonb_typeof(public.bcr_profile_card_v1(pg_temp.pid(1))->'ratings')='array','champs de la carte');
select pg_temp.check_ok(not (public.bcr_profile_card_v1(pg_temp.pid(1))::text ~ '(ZZ9923|member\||cle_interne|revision|can_edit|Bio)'),
  'aucun numéro ni champ privé');
select pg_temp.check_ok(public.bcr_profile_card_v1(pg_temp.pid(9)) @> '{"ok":true,"kind":"amateur","club":null}'
  and not (public.bcr_profile_card_v1(pg_temp.pid(9))::text ~ 'Club privé'),'mineur : champs masqués');
select pg_temp.check_ok(public.bcr_profile_card_v1(pg_temp.pid(8))->>'code'='unavailable','fiche suspendue');
select pg_temp.check_ok(public.bcr_profile_card_v1('BCR-inconnu')->>'code'='unavailable','fiche inconnue');
select pg_temp.check_ok(public.bcr_profile_card_v1(null)->>'code'='invalid_input','paramètre nul');
reset role;
set local role authenticated;
select pg_temp.login(5);
select pg_temp.check_ok(public.bcr_profile_card_v1(pg_temp.pid(9)) @> '{"club":"Club privé"}','mineur : sa propre carte');

-- 8. Règle de suivi : répertoire public ou tutelle.
reset role;
select pg_temp.check_ok(bcr_app.can_follow(pg_temp.u(4),pg_temp.pid(4)) and not bcr_app.can_follow(pg_temp.u(4),pg_temp.pid(8))
  and bcr_app.can_follow(pg_temp.u(3),pg_temp.pid(8)),'règle de suivi');
select pg_temp.check_ok((select count(*) from bcr_app.visible_favorites where user_id=pg_temp.u(2))=7,'vue des favoris visibles');
select pg_temp.check_ok(not exists(select from bcr_app.favorites where user_id=pg_temp.u(2) and id_bcr=pg_temp.pid(7)),'fiche suspendue retirée');

do $$ begin
 if exists(select from pg_temp.failures) then
  raise exception 'Échecs : %',(select string_agg(label,' | ' order by n) from pg_temp.failures);
 end if;
end $$;
select 'Suite 23 réussie' as resultat;
rollback;
