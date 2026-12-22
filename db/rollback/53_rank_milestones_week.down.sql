-- Retrait de 53 : remet refresh_v1() de 42. Les faux jalons retirés ne sont pas recréés.
create or replace function bcr_stats.refresh_v1() returns bigint language plpgsql
set search_path=pg_catalog,bcr_stats as $$
declare n bigint;
begin
 n:=refresh_core_v1();
 perform refresh_ratings_v2();
 perform refresh_rankings_v1();
 perform refresh_divisions_v1();
 perform refresh_partner_milestones_v1();
 return n;
end $$;
revoke all on function bcr_stats.refresh_v1() from public,anon,authenticated;
drop function bcr_stats.settle_rank_milestones_v1();
