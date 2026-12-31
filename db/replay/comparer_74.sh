#!/bin/bash
# 74 : la même suite de changements dans deux bases, ancienne et nouvelle actualisation. Chaque ligne doit dire IDENTIQUE.
cd "$(dirname "$0")/../.." || exit 1
export PGOPTIONS='-c client_min_messages=warning'
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
if [ -z "$1" ]; then
  bash db/replay/rejouer.sh bcr74_modele 73 && psql -qXAt -v ON_ERROR_STOP=1 -d bcr74_modele -v weeks=68 -v players=160 -v per=40 -f db/replay/matchs_fictifs.sql >/dev/null || exit 1
  bash "$0" 1 >"$T/1" 2>&1 & bash "$0" 2 >"$T/2" 2>&1 & wait; cat "$T/1" "$T/2"
  for d in modele old1 neu1 old2 neu2; do psql -qXAt -d postgres -c "drop database if exists bcr74_$d"; done
  ! grep -qE "DIFFÉRENT|ERROR" "$T/1" "$T/2" && [ "$(cat "$T/1" "$T/2" | grep -c IDENTIQUE)" = 18 ]; exit
fi
S=$1; O=bcr74_old$S; N=bcr74_neu$S
for d in $O $N; do psql -qXAt -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists $d" -c "create database $d template bcr74_modele" || sleep 1; done
psql -qXAt -v ON_ERROR_STOP=1 -d $N -1 -f db/backend/74_light_refresh.sql || exit 1
cmp(){
  local t q="select 'milestones', count(*), coalesce(sum(hashtextextended((player,pool,kind,version,week,tier,rating,rank,board)::text,0)),0) from bcr_stats.milestones_v1"
  for t in seats_v1 ratings_v2 ranking_players_v1 ranking_pairs_v1 rankings_v1 divisions_v1 rating_levels_v2 division_seasons rankings_state_v1 ${1:+ratings_v1}; do
    q="$q union all select '$t', count(*), coalesce(sum(hashtextextended(t::text,0)),0) from bcr_stats.$t t"; done
  [ -n "$1" ] && psql -qXAt -d $N -c "select bcr_stats.refresh_ratings_v1()" >/dev/null
  psql -qXAt -d $O -c "$q" | sort >$T/o; psql -qXAt -d $N -c "$q" | sort >$T/n
  diff $T/o $T/n && echo "IDENTIQUE" || echo "DIFFÉRENT"; }
step(){ local d r=""; for d in $O $N; do psql -qXAt -v ON_ERROR_STOP=1 -d $d -c "$2" >/dev/null || r=ERROR; done; echo "$1 : $r $(cmp)"; }
R="select bcr_stats.refresh_v1();"
step "première actualisation" "$R"
if [ "$S" = 1 ]; then
step "sans changement" "$R"
step "nouveaux matchs, semaine récente" "select count(public.gen('n',68,k,160)) from generate_series(1,9) k; select public.observe(); $R"
step "nouveaux matchs, vieille semaine" "select count(public.gen('v',12,k,160)) from generate_series(1,9) k; select public.observe(); $R"
step "correction : une observation contredit des résultats" "update bcr_actif.observations set detail=jsonb_set(detail,'{score}','[[21,3],[21,4]]') where hashtext(ref||j)%40=0; $R"
step "correction de score" "update bcr_actif.resultats set manches='[[21,3],[21,4]]',vainqueur='A' where hashtext(ref||jour)%40=0; update bcr_actif.reception set manches='[[21,3],[21,4]]' where hashtext(ref||jour)%40=0; $R"
step "gagnant inversé" "update bcr_actif.resultats r set manches='[[3,21],[4,21]]',vainqueur='B' where hashtext(ref||jour)%40=0; update bcr_actif.reception set manches='[[3,21],[4,21]]' where hashtext(ref||jour)%40=0; update bcr_actif.observations set detail=detail||'{\"score\":[[3,21],[4,21]],\"gagnant\":\"B\"}' where hashtext(ref||j)%40=0; $R"
else
step "tournoi exclu puis inclus (admin)" "set session_replication_role=replica; insert into bcr_app.rating_events(event_id,included,body,decided_by) values(md5('ev20')::uuid,false,null,md5('x')::uuid) ; $R"
step "décision retirée" "delete from bcr_app.rating_events; $R"
step "tableau renommé" "update bcr_actif.resultats set discipline='SMC' where discipline='SMB' and tournoi=md5('ev30')::uuid; update bcr_actif.reception set discipline='SMC' where discipline='SMB' and tournoi=md5('ev30')::uuid; update bcr_actif.observations set detail=jsonb_set(detail,'{tableau}','\"SMC\"') where detail->>'tableau'='SMB' and tid=md5('ev30')::uuid; $R"
step "nouvelle calibration" "delete from bcr_stats.rating_calibration_v2; $R"
step "profil masqué" "insert into bcr_app.player_settings(id_bcr,is_public) select id_bcr,false from bcr_actif.registre order by 1 limit 20; $R"
step "deux passages dans la même transaction" "begin; $R select count(public.gen('d',50,k,160)) from generate_series(1,5) k; select public.observe(); $R $R commit;"
step "cotes effacées à la main" "delete from bcr_stats.ratings_v2 where period_start>'2026-03-01'; $R"
step "places effacées" "delete from bcr_stats.seats_v1; $R"
fi; echo "ancienne cote v1 : $(cmp v1)"
