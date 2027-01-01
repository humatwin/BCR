#!/bin/bash
# 75 : les mêmes matchs par le circuit actuel, par l'archive seule, ou moitié-moitié. Places, cotes, classements et divisions identiques.
cd "$(dirname "$0")/../.." || exit 1
export PGOPTIONS='-c client_min_messages=warning'
T=$(mktemp -d); trap 'rm -rf "$T"; for d in modele actuel tout moitié tournois; do psql -qXAt -d postgres -c "drop database if exists \"bcr75_$d\""; done' EXIT
q(){ psql -qXAt -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
mk(){ q postgres -c "drop database if exists \"$1\"" -c "create database \"$1\" template $2"; }
sig(){ local t s="select 'milestones', count(*), coalesce(sum(hashtextextended((player,pool,kind,version,week,tier,rating,rank,board)::text,0)),0) from bcr_stats.milestones_v1"
  for t in seats_v1 ratings_v2 rating_weeks_v2 ranking_players_v1 ranking_pairs_v1 rankings_v1 divisions_v1 rating_levels_v2 division_seasons; do
    s="$s union all select '$t', count(*), coalesce(sum(hashtextextended(t::text,0)),0) from bcr_stats.$t t"; done; q "$1" -c "$s" | sort; }
bash db/replay/rejouer.sh bcr75_modele 74 && q bcr75_modele -v weeks=68 -v players=160 -v per=40 -f db/replay/matchs_fictifs.sql >/dev/null && q bcr75_modele -f db/replay/archive_fictive.sql || exit 1
mk bcr75_actuel bcr75_modele
q bcr75_modele -1 -f db/backend/75_archive_seats.sql || exit 1
for v in tout moitié tournois; do mk "bcr75_$v" bcr75_modele; echo "$v : $(q "bcr75_$v" -c "select public.archive_only('$v')") matchs laissés à l'archive seule"; done
for d in actuel tout moitié tournois; do (q "bcr75_$d" -c "select bcr_stats.refresh_v1()" >"$T/$d.n" && sig "bcr75_$d" >"$T/$d") & done; wait
r=0; for v in tout moitié tournois; do if [ -s "$T/$v" ] && diff "$T/actuel" "$T/$v"; then echo "$v : IDENTIQUE"; else echo "$v : DIFFÉRENT"; r=1; fi; done
exit $r
