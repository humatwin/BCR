-- Retrait de 23 à vide uniquement, sans CASCADE. Refusé dès qu'un favori existe : l'ancienne règle de 06
-- (réglage public explicite) refuserait la plupart d'entre eux. Restaure la règle de suivi de 06.
lock table bcr_app.favorites,bcr_app.favorite_requests in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.favorites) then raise exception 'Favoris présents. Retrait refusé.' using errcode='55000'; end if;
end $$;
drop function public.bcr_favorite_set_v1(text,boolean),public.bcr_favorites_v1(integer,integer),
  public.bcr_favorite_state_v1(text[]),public.bcr_find_events_v2(text,integer,integer),
  public.bcr_profile_card_v1(text),
  bcr_app.my_favorites(uuid),bcr_app.my_profiles(uuid),bcr_app.profile_avatar(text),bcr_app.favorite_account(uuid),
  bcr_app.favorite_error(text),bcr_app.favorite_rate(uuid),bcr_app.favorite_limit();
drop table bcr_app.favorite_requests;
create or replace function bcr_app.can_follow(account_id uuid,player_id text) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(select from bcr_app.player_settings where id_bcr=player_id and is_public)
 or exists(select from bcr_app.guardians where user_id=account_id and id_bcr=player_id)
$$;
