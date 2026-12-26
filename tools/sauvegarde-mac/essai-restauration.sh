#!/bin/bash
# Restaure une copie dans un PostgreSQL local temporaire, affiche les comptes, puis efface tout.
#   essai-restauration.sh [fichier.dump]   (par défaut, la copie la plus récente)
# Ne se connecte jamais à Supabase.
set -euo pipefail
umask 077
# Sans langue définie, PostgreSQL refuse de démarrer sur macOS.
export LC_ALL=C

HOME_DIR="${BCR_BACKUP_HOME:-$HOME/Library/Application Support/BCR-sauvegardes}"
DEST="${BCR_BACKUP_DEST:-$HOME/BCR-sauvegardes}"
# shellcheck source=/dev/null
. "$HOME_DIR/config"
unset PGHOST PGPORT PGUSER PGDATABASE PGPASSWORD PGSSLMODE
DUMP="${1:-$(ls -1 "$DEST"/bcr-????-??-??-??????.dump | sort | tail -n 1)}"
# Chemin court : un socket Unix est limité à environ 100 caractères.
TMP="$(mktemp -d /tmp/bcr-essai.XXXXXX)"
finish() {
  "$PG_BIN/pg_ctl" -D "$TMP/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "/tmp/bcr-essai.${TMP##*.}"
}
trap finish EXIT

"$PG_BIN/initdb" -D "$TMP/data" -U postgres -A trust --encoding=UTF8 --locale=C >/dev/null
"$PG_BIN/pg_ctl" -D "$TMP/data" -w -l "$TMP/log" -o "-k $TMP -c listen_addresses=''" start >/dev/null
SQL=("$PG_BIN/psql" -X -q -h "$TMP" -U postgres -v ON_ERROR_STOP=1)
"${SQL[@]}" -d postgres -c "create database essai" -c "create role anon" \
  -c "create role authenticated" -c "create role service_role"
"${SQL[@]}" -d essai -c "drop schema public" -c "create schema extensions" \
  -c "create extension pgcrypto schema extensions" \
  -c "create extension \"uuid-ossp\" schema extensions" \
  -c "create extension pg_trgm schema extensions" \
  -c "create extension unaccent schema extensions"

# Les objets liés à des extensions propres à Supabase peuvent manquer ici.
# Les données, elles, doivent toutes entrer.
"$PG_BIN/pg_restore" -h "$TMP" -U postgres -d essai --no-owner --no-privileges "$DUMP" 2>"$TMP/erreurs" || true
echo "Copie : $(basename "$DUMP")"
echo "Erreurs de restauration : $(grep -c 'pg_restore: error' "$TMP/erreurs" || true)"
grep 'pg_restore: error' "$TMP/erreurs" | cut -c1-220 || true
EXPECTED="$("$PG_BIN/pg_restore" --list "$DUMP" | grep -c ' TABLE DATA ')"
LOST="$(grep -cE 'COPY failed|COPY .* error|relation .* does not exist' "$TMP/erreurs" || true)"
echo "Tables avec données dans la copie : $EXPECTED ; en échec : $LOST"
"${SQL[@]}" -d essai -At -F ' : ' -c "
select 'comptes', count(*) from auth.users
union all select 'fiches associées', count(*) from bcr_app.player_claims
union all select 'participations', count(*) from bcr_actif.participations
union all select 'résultats', count(*) from bcr_actif.resultats
union all select 'cotes', count(*) from bcr_stats.ratings_v2"
[ "$LOST" -eq 0 ]
