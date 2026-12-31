#!/bin/bash
# Usage : rejouer.sh base [dernière migration]. Recrée une base jetable et y rejoue le schéma. Voir README.md.
D=${1:?nom de la base jetable}; LAST=${2:-999}; cd "$(dirname "$0")/.." || exit 1
case "${PGHOST:-}" in /*|localhost|127.0.0.1) ;; *) echo "PGHOST doit être local"; exit 1;; esac
case "$D" in postgres|template*) echo "Nom refusé"; exit 1;; esac
export PGOPTIONS='-c client_min_messages=warning'
psql -qXAt -v ON_ERROR_STOP=1 -d postgres -c "drop database if exists \"$D\"" -c "create database \"$D\"" || exit 1
P="psql -v ON_ERROR_STOP=1 -qX -d $D"
$P -f replay/simulacres.sql >/dev/null 2>&1 || { echo "ÉCHEC simulacres.sql"; exit 1; }
KNOWN=" 48 52 55 57 58 62 63 65 "; bad=0
for f in collecteurs.sql snapshot-20261214/01_tables.sql snapshot-20261214/02_routines.sql snapshot-20261214/seed-reference.sql \
  $(ls backend/*.sql | sed '/28_photo/i historique.sql'); do
  n=$(basename "$f" | grep -oE '^[0-9]+'); case $f in backend/*) [ "$((10#$n))" -gt "$LAST" ] && continue;; esac
  # Une transaction par fichier. Les extensions http et pg_cron sont simulées.
  sed -E '/create extension if not exists (http|pg_cron)/d;/^(begin|commit);$/d' "$f" | $P -1 -f - >/tmp/rejouer.$$ 2>&1 && continue
  if [[ $f == backend/* && $KNOWN == *" $n "* ]]; then echo "sautée (hors dépôt) : $f"; else echo "ÉCHEC $f"; grep -m3 ERROR /tmp/rejouer.$$; bad=1; fi
done
rm -f /tmp/rejouer.$$; exit $bad
