#!/bin/bash
# Copie quotidienne de la base de production BCR sur le Mac. Lecture seule sur la base.
#   sauvegarder.sh           copie si la dernière réussie a plus de 20 h
#   sauvegarder.sh --force   copie tout de suite
# Le mot de passe vient du trousseau macOS. Il n'est jamais écrit ni affiché.
set -euo pipefail
umask 077

HOME_DIR="${BCR_BACKUP_HOME:-$HOME/Library/Application Support/BCR-sauvegardes}"
DEST="${BCR_BACKUP_DEST:-$HOME/BCR-sauvegardes}"
KEYCHAIN_ITEM="bcr-sauvegarde-production"
KEEP_DAILY=14
KEEP_MONTHLY=12
MIN_AGE_MIN=1200
WARN_AFTER_MIN=2880
# Les schémas propres à Supabase (realtime, vault, graphql) sont recréés par Supabase.
SCHEMAS=(--schema='bcr_*' --schema=public --schema=auth --schema=storage --schema=supabase_migrations)

# shellcheck source=/dev/null
. "$HOME_DIR/config"   # PGHOST PGPORT PGUSER PGDATABASE PG_BIN
export PGHOST PGPORT PGUSER PGDATABASE
export PGSSLMODE="${PGSSLMODE:-require}" PGCONNECT_TIMEOUT=20
mkdir -p "$DEST"
chmod 700 "$DEST"
LOG="$DEST/journal.log"
STAMP="$DEST/.derniere-reussite"

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOG"; }
notify() {
  command -v osascript >/dev/null &&
    osascript -e "display notification \"$1\" with title \"Sauvegarde BCR\"" >/dev/null 2>&1 || true
}

if [ "${1:-}" != --force ] && [ -n "$(find "$STAMP" -mmin "-$MIN_AGE_MIN" 2>/dev/null)" ]; then exit 0; fi

LOCK="$DEST/.verrou"
# Un verrou de plus de 3 h vient d'un arrêt brutal du Mac.
[ -z "$(find "$LOCK" -maxdepth 0 -mmin +180 2>/dev/null)" ] || rmdir "$LOCK"
mkdir "$LOCK" 2>/dev/null || exit 0
PART="$DEST/.en-cours.dump"
JOBS="$DEST/.en-cours.csv"

finish() {
  code=$?
  trap - EXIT
  rm -f "${PART:?}" "${JOBS:?}"
  rmdir "$LOCK" 2>/dev/null || true
  if [ "$code" -ne 0 ]; then
    log "ECHEC (code $code)"
    # Une panne de réseau passagère ne dérange pas : l'essai suivant a lieu dans l'heure.
    if [ -z "$(find "$STAMP" -mmin "-$WARN_AFTER_MIN" 2>/dev/null)" ]; then
      notify "Aucune copie réussie depuis 2 jours. Voir BCR-sauvegardes/journal.log."
    fi
  fi
  exit "$code"
}
trap finish EXIT
trap 'exit 130' INT TERM

if [ -z "${PGPASSWORD:-}" ]; then
  PGPASSWORD="$(security find-generic-password -s "$KEYCHAIN_ITEM" -w 2>/dev/null)" ||
    { log "mot de passe absent du trousseau"; exit 2; }
fi
export PGPASSWORD

"$PG_BIN/pg_dump" --format=custom --compress=6 --no-password --lock-wait-timeout=30s \
  "${SCHEMAS[@]}" --file="$PART" 2>>"$LOG"
"$PG_BIN/psql" -X -q --no-password -v ON_ERROR_STOP=1 \
  -c "copy (select jobid,jobname,schedule,command,active from cron.job order by jobid) to stdout with csv header" \
  >"$JOBS" 2>>"$LOG"

# Une copie illisible ou sans les comptes ne remplace jamais une bonne copie.
CONTENTS="$("$PG_BIN/pg_restore" --list "$PART" 2>>"$LOG")"
for table in "auth users" "bcr_app player_claims" "bcr_actif participations"; do
  grep -q "TABLE DATA $table " <<<"$CONTENTS" || { log "table absente : $table"; exit 3; }
done
# Lit et décompresse toutes les données, sans rien écrire.
"$PG_BIN/pg_restore" --data-only --file=/dev/null "$PART" 2>>"$LOG"

NAME="bcr-$(date '+%Y-%m-%d-%H%M%S')"
mv "$JOBS" "$DEST/$NAME.taches.csv"
mv "$PART" "$DEST/$NAME.dump"
touch "$STAMP"
log "OK $NAME.dump $(wc -c <"$DEST/$NAME.dump" | tr -d ' ') octets"

# Garde les 14 dernières copies et la première de chacun des 12 derniers mois.
ALL="$(cd "$DEST" && ls -1 bcr-????-??-??-??????.dump | sort)"
KEEP="$(tail -n "$KEEP_DAILY" <<<"$ALL"; awk '!seen[substr($0,5,7)]++' <<<"$ALL" | tail -n "$KEEP_MONTHLY")"
while IFS= read -r old; do
  grep -qxF "$old" <<<"$KEEP" || rm -f "${DEST:?}/${old:?}" "${DEST:?}/${old%.dump}.taches.csv"
done <<<"$ALL"
