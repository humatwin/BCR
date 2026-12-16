-- Retrait de 17, à vide uniquement (aucune décision de sexe de classement), sans CASCADE.
-- Restaure l'actualisation de 16. Les cotes v1 et v2 ne changent pas.
lock table bcr_app.ranking_genders in access exclusive mode;
do $$ begin
  if exists(select from bcr_app.ranking_genders)
  then raise exception 'Décisions de classement présentes. Retrait refusé.' using errcode='55000'; end if;
end $$;

drop function public.bcr_admin_set_ranking_gender_v1(text,text,text),
  public.bcr_admin_ranking_genders_v1(text,int,int),
  public.bcr_ranking_position_v1(text),
  public.bcr_ranking_filters_v1(text),
  public.bcr_rankings_v1(text,text,text,text,int,int,timestamptz),
  bcr_app.ranking_item(bcr_stats.rankings_v1),
  bcr_app.ranking_error(text);

create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 return n;
end $$;
revoke all on function bcr_stats.refresh_v1() from public,anon,authenticated;

drop function bcr_stats.refresh_rankings_v1(),bcr_stats.rankings_at_v1(date),
  bcr_stats.refresh_ranking_players_v1(),bcr_stats.ranking_active_v1(date,date),
  bcr_stats.ranking_board_v1(text,text);
drop table bcr_stats.rankings_state_v1,bcr_stats.rankings_v1,bcr_stats.ranking_players_v1;
drop table bcr_app.ranking_genders;
