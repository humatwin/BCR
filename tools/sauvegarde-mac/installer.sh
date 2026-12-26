#!/bin/bash
# Installe la copie automatique : essai chaque heure et à l'ouverture de session, une copie par jour.
# Prérequis : le fichier config et le mot de passe dans le trousseau (voir README.md).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
HOME_DIR="$HOME/Library/Application Support/BCR-sauvegardes"
LABEL="ca.bcrapp.sauvegarde"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

[ -f "$HOME_DIR/config" ] || { echo "Il manque $HOME_DIR/config"; exit 1; }
security find-generic-password -s bcr-sauvegarde-production >/dev/null 2>&1 ||
  { echo "Il manque le mot de passe dans le trousseau"; exit 1; }

install -m 700 "$HERE/sauvegarder.sh" "$HERE/essai-restauration.sh" "$HOME_DIR/"
mkdir -p "$HOME/Library/LaunchAgents"
cat >"$PLIST" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array>
<string>/usr/bin/caffeinate</string><string>-i</string>
<string>$HOME_DIR/sauvegarder.sh</string></array>
<key>StartInterval</key><integer>3600</integer>
<key>RunAtLoad</key><true/>
<key>ProcessType</key><string>Background</string>
</dict></plist>
X
plutil -lint "$PLIST"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Copie automatique installée."
