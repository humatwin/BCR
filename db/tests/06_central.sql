-- Uniquement sur le staging vide. Comptes, profils et données de test disparaissent au ROLLBACK.
begin;
set local statement_timeout='8s';
set local search_path=pg_catalog,bcr_app;
do $$ begin
 if to_regclass('cron.job') is not null or exists(select from auth.users)
   or exists(select from bcr_actif.registre) or exists(select from bcr_sync.runs where src<>'bc')
   or exists(select from pg_trigger where tgrelid='auth.users'::regclass and not tgisinternal)
 then raise exception 'Exige un staging vide sans tâches ni déclencheurs Auth'; end if;
end $$;
-- Identifiants fictifs reproductibles, aucun appel réseau.
create function pg_temp.uid(i int) returns uuid language sql immutable as $$
 select md5('test-account-'||i)::uuid
$$;
create function pg_temp.pid(i int) returns text language sql immutable as $$
 select 'BCR-'||md5('test-player-'||i)::uuid
$$;
insert into auth.users(id) select pg_temp.uid(i) from generate_series(1,4) i;
insert into users(user_id) select id from auth.users;
insert into bcr_actif.registre(id_bcr,nom,cle_interne)
select pg_temp.pid(i),'Nom identique',case when i=4 then 'amateur|'||pg_temp.uid(1) else 'member|QC000'||i end
 from generate_series(1,4) i;

do $$
declare
 a uuid:=pg_temp.uid(1); b uuid:=pg_temp.uid(2); admin_id uuid:=pg_temp.uid(3);
 p text:=pg_temp.pid(1); q text:=pg_temp.pid(2);
 proof uuid; second_proof uuid; parent_proof uuid;
 club uuid; m uuid; ev uuid:=md5('event')::uuid;
begin
 if (select count(*) from players)<>4 or exists(select from players where is_public)
    or exists(select from player_claims) then raise exception 'Profil initial'; end if;
 insert into user_roles(user_id,role) values(a,'athlete'),(a,'parent'),(a,'coach'),
   (b,'athlete'),(b,'parent'),(admin_id,'admin');
 begin
   insert into user_roles(user_id,role) values(b,'guest');
   raise exception 'Invité enregistré';
 exception when check_violation then null; end;

 -- Aucune approbation administrative du photographe. La case ne peut pas être présélectionnée par défaut.
 insert into photographer_contracts(version,body) values('test-1','Texte fictif'),('test-2','Texte fictif révisé');
 begin
   insert into photographer_acceptances(user_id,version) values(a,'test-1');
   raise exception 'Case absente';
 exception when not_null_violation then null; end;
 begin
   insert into photographer_acceptances(user_id,version,checked) values(a,'test-1',false);
   raise exception 'Case refusée';
 exception when check_violation then null; end;
 begin
   insert into user_roles(user_id,role) values(a,'photographer');
   raise exception 'Rôle sans contrat';
 exception when check_violation then null; end;
 insert into photographer_acceptances(user_id,version,checked,accepted_at)
 values(a,'test-1',true,'1999-01-01');
 if exists(select from photographer_acceptances where accepted_at<transaction_timestamp())
 then raise exception 'Horodatage non fiable'; end if;
 begin
   insert into photographer_acceptances(user_id,version,checked) values(a,'test-1',true);
   raise exception 'Acceptation dupliquée';
 exception when unique_violation then null; end;
 begin
   update photographer_contracts set body='Réécriture';
   raise exception 'Texte remplacé';
 exception when sqlstate '55000' then null; end;
 begin
   delete from photographer_acceptances;
   raise exception 'Preuve effacée';
 exception when sqlstate '55000' then null; end;
 begin
   insert into user_roles(user_id,role,contract_version) values(b,'photographer','test-1');
   raise exception 'Signature empruntée';
 exception when foreign_key_violation then null; end;
 begin
   insert into user_roles(user_id,role,contract_version) values(a,'photographer','test-2');
   raise exception 'Autre version';
 exception when foreign_key_violation then null; end;
 insert into user_roles(user_id,role,contract_version) values(a,'photographer','test-1');
 if (select count(*) from user_roles where user_id=a)<>4 then raise exception 'Cumul de rôles'; end if;

 -- Les favoris et les liens de gestion restent indépendants.
 -- Depuis la migration 23, le suivi suit le répertoire public : seule une suspension explicite le refuse.
 insert into player_settings(id_bcr,is_public) values(p,false);
 begin
  insert into favorites(user_id,id_bcr) values(a,p);
  raise exception 'Suivi privé';
 exception when insufficient_privilege then null; end;
 update player_settings set is_public=true where id_bcr=p;
 insert into favorites(user_id,id_bcr) values(a,p);
 if exists(select from guardians) or (select count(*) from visible_favorites)<>1
 then raise exception 'Favori ou gestion'; end if;
 update player_settings set is_public=false where id_bcr=p;
 if exists(select from visible_favorites) then raise exception 'Retrait de visibilité'; end if;
 begin
  insert into identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
   values(a,p,'guardian','manual','test',b);
  raise exception 'Décision non autorisée';
 exception when insufficient_privilege then null; end;
 insert into identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
   values(a,q,'guardian','manual','parent-test',admin_id) returning verification_id into parent_proof;
 insert into guardians(user_id,id_bcr,verification_id) values(a,q,parent_proof);
 insert into favorites(user_id,id_bcr) values(a,q);
 if (select count(*) from visible_favorites)<>1 then raise exception 'Suivi parental'; end if;

 -- Ne pas confondre une preuve parentale, un favori et la propriété du profil.
 begin
  insert into player_claims(user_id,id_bcr,status,verification_id) values(a,q,'approved',parent_proof);
  raise exception 'Preuve détournée';
 exception when foreign_key_violation then null; end;
 begin
  insert into amateur_profiles(user_id,id_bcr) values(a,p);
  raise exception 'Appropriation amateur';
 exception when check_violation then null; end;
 insert into amateur_profiles(user_id,id_bcr) values(a,pg_temp.pid(4));
 begin
  insert into identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
    values(b,pg_temp.pid(4),'athlete','manual','test-amateur',admin_id);
  raise exception 'Revendication du profil amateur';
 exception when check_violation then null; end;
 insert into identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
   values(a,p,'athlete','manual','sport-test',admin_id) returning verification_id into proof;
 begin
  insert into player_claims(user_id,id_bcr,status,verification_id) values(a,q,'approved',proof);
  raise exception 'Homonyme';
 exception when foreign_key_violation then null; end;
 begin
  insert into player_claims(user_id,id_bcr,status,verification_id) values(b,p,'approved',proof);
  raise exception 'Compte différent';
 exception when foreign_key_violation then null; end;
 insert into player_claims(user_id,id_bcr) values(a,p);
 begin
  update player_claims set status='approved' where user_id=a;
  raise exception 'Approbation sans preuve';
 exception when check_violation then null; end;
 update player_claims set status='approved',verification_id=proof where user_id=a;
 insert into identity_verifications(user_id,id_bcr,purpose,method,evidence_ref,verified_by)
   values(b,p,'athlete','manual','sport-test-2',admin_id) returning verification_id into second_proof;
 begin
  insert into player_claims(user_id,id_bcr,status,verification_id) values(b,p,'approved',second_proof);
  raise exception 'Double propriétaire';
 exception when unique_violation then null; end;
 if not exists(select from amateur_profiles where user_id=a and id_bcr=pg_temp.pid(4))
   or (select count(*) from players)<>4 then raise exception 'Historique amateur perdu'; end if;
 -- Deux clubs pour le même entraîneur, avec validation distincte par club.
 for i in 1..2 loop
  insert into clubs(name) values('Club test '||i) returning club_id into club;
  insert into club_coaches(club_id,user_id,verified_by) values(club,a,admin_id);
  insert into club_members(club_id,id_bcr) values(club,p);
 end loop;
 begin
  insert into club_coaches(club_id,user_id,verified_by) values(club,b,admin_id);
  raise exception 'Rôle entraîneur manquant';
 exception when foreign_key_violation then null; end;

 insert into events(event_id,title,starts_on) values(ev,'Test',date '2025-01-01');
 begin
  insert into media(author_id,author_role,kind) values(b,'photographer','photo');
  raise exception 'Dépôt sans signature';
 exception when insufficient_privilege then null; end;
 begin
  insert into media(author_id,author_role,kind,event_id,contract_version)
  values(a,'photographer','photo',ev,'test-2');
  raise exception 'Contrat du dépôt différent';
 exception when check_violation then null; end;
 insert into media(author_id,author_role,kind,event_id)
 values(a,'photographer','photo',ev) returning media_id into m;
 delete from user_roles where user_id=a and role='photographer';
 if not exists(select from media where media_id=m and contract_version='test-1')
 then raise exception 'Preuve du dépôt perdue'; end if;
 begin
  update media set author_id=b where media_id=m;
  raise exception 'Changement auteur';
 exception when sqlstate '55000' then null; end;
 insert into bcr_actif.participations(tournoi,jour,rencontre,cote,place,id_bcr,nom,cle_locale,methode,nature)
 values(ev,'2025-01-01','lot1-1','A',1,p,'Test','test','fixture','résultat');
 insert into media_players(media_id,id_bcr,event_id,jour,rencontre) values(m,p,ev,'2025-01-01','lot1-1');
 begin
  insert into media_players(media_id,id_bcr,event_id,jour,rencontre) values(m,q,ev,'2025-01-01','lot1-1');
  raise exception 'Attribution à un absent';
 exception when foreign_key_violation then null; end;
 begin
  insert into media_players(media_id,id_bcr,jour) values(m,q,'2025-01-01');
  raise exception 'Référence incomplète';
 exception when check_violation then null; end;
 insert into media_players(media_id,id_bcr) values(m,q);
 if exists(select from matches) or exists(select from ratings) or exists(select from rating_history)
 then raise exception 'Une participation seule ne vaut pas un résultat'; end if;
end $$;

-- Même en connaissant les noms des objets, les clients ne peuvent pas y accéder.
do $$ declare r text;
begin
 if exists(select from pg_class where relnamespace='bcr_app'::regnamespace and relkind='r' and not relrowsecurity)
 then raise exception 'RLS absente'; end if;
 foreach r in array array['anon','authenticated','service_role'] loop
  if has_schema_privilege(r,'bcr_app','usage') or exists(
    select from pg_class where relnamespace='bcr_app'::regnamespace and relkind in ('r','v')
    and has_table_privilege(r,oid,'SELECT,INSERT,UPDATE,DELETE'))
  then raise exception 'Privilèges inattendus pour %',r; end if;
 end loop;
end $$;
set local role authenticated;
do $$ begin
 begin perform 1 from bcr_app.players; raise exception 'Lecture directe'; exception when insufficient_privilege then null; end;
 begin delete from bcr_app.user_roles; raise exception 'Écriture directe'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'OK' as resultat, (select count(*) from bcr_app.users) comptes,
 (select count(*) from bcr_app.club_coaches) clubs_geres,
 (select count(*) from bcr_app.media_players) attributions;
rollback;
