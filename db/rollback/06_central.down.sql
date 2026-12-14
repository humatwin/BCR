-- Retour arrière de 06 uniquement. Arrêt immédiat si une table contient des données.
-- Exécuter dans une transaction. RESTRICT protège les dépendances ajoutées ensuite.
lock table bcr_app.users,
  bcr_app.photographer_contracts,
  bcr_app.photographer_acceptances,
  bcr_app.user_roles,
  bcr_app.player_settings,
  bcr_app.identity_verifications,
  bcr_app.amateur_profiles,
  bcr_app.player_claims,
  bcr_app.favorites,
  bcr_app.guardians,
  bcr_app.clubs,
  bcr_app.club_coaches,
  bcr_app.club_members,
  bcr_app.events,
  bcr_app.media,
  bcr_app.media_players in access exclusive mode;
do $$
declare t regclass; populated boolean;
begin
  for t in select oid::regclass from pg_class
    where relnamespace='bcr_app'::regnamespace and relkind='r'
  loop
    execute format('select exists(select from %s)',t) into populated;
    if populated then
      raise exception 'Retour arrière refusé, % contient des données', t using errcode='55000';
    end if;
  end loop;
end $$;
drop view bcr_app.ratings, bcr_app.rating_history, bcr_app.matches,
  bcr_app.visible_favorites,bcr_app.players restrict;
drop table bcr_app.media_players restrict;
drop table bcr_app.media restrict;
drop table bcr_app.events restrict;
drop table bcr_app.club_members restrict;
drop table bcr_app.club_coaches restrict;
drop table bcr_app.clubs restrict;
drop table bcr_app.guardians restrict;
drop table bcr_app.favorites restrict;
drop table bcr_app.player_claims restrict;
drop table bcr_app.amateur_profiles restrict;
drop table bcr_app.identity_verifications restrict;
drop table bcr_app.player_settings restrict;
drop table bcr_app.user_roles restrict;
drop table bcr_app.photographer_acceptances restrict;
drop table bcr_app.photographer_contracts restrict;
drop table bcr_app.users restrict;
drop function bcr_app.stamp_author() restrict;
drop function bcr_app.check_follow() restrict;
drop function bcr_app.can_follow(uuid,text) restrict;
drop function bcr_app.check_reviewer() restrict;
drop function bcr_app.check_amateur() restrict;
drop function bcr_app.contract_record() restrict;
drop schema bcr_app restrict;
