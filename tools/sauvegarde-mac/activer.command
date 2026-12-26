#!/bin/bash
# À ouvrir par double-clic. Demande le mot de passe de la base, le range dans le trousseau,
# fait une première copie, l'essaie en local, puis installe la copie automatique.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ITEM="bcr-sauvegarde-production"
echo "Colle le mot de passe de la base BCR (production), puis Entrée. Il reste invisible."
echo "macOS le demande deux fois."
security add-generic-password -U -a postgres -s "$ITEM" -l "BCR sauvegarde production" -w
echo "Première copie en cours, une à cinq minutes..."
if ! "$HERE/sauvegarder.sh" --force; then
  security delete-generic-password -s "$ITEM" >/dev/null 2>&1 || true
  echo "La copie a échoué (mot de passe ou connexion). Rien n'est installé. Détail :"
  tail -n 5 "$HOME/BCR-sauvegardes/journal.log"
  exit 1
fi
RESULT="$HOME/BCR-sauvegardes/essai-restauration.txt"
"$HERE/essai-restauration.sh" >"$RESULT" 2>&1 || echo "L'essai de restauration a signalé un problème."
cat "$RESULT"
"$HERE/installer.sh"
echo "Terminé. Tu peux fermer cette fenêtre."
