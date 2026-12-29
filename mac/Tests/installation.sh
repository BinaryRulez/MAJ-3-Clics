#!/bin/bash
# installation.sh <archive ancienne> <archive neuve> : première installation, mise à jour, réinstallation, archive abîmée.
set -euo pipefail
. "$(dirname "$0")/commun.sh"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$RACINE/mac/Resources/Info.plist")"

MAJ3_ZIP="$1" /bin/bash "$RACINE/install.sh"
est_version 0.0.1 || non "ancienne version installée"
attendre 30 "ancienne version ouverte" une_copie
sleep 5; une_copie || non "toujours ouverte"
P="$(pgrep -f "$BIN")"

MAJ3_ZIP="$2" /bin/bash "$RACINE/install.sh"
est_version "$VERSION" || non "version $VERSION en place"
attendre 30 "nouvelle version ouverte" une_copie
[ "$(pgrep -f "$BIN")" != "$P" ] || non "l'ancienne tourne encore"

# Comme avec « curl | bash ».
MAJ3_ZIP="$2" /bin/bash < "$RACINE/install.sh"
attendre 30 "réinstallée et ouverte" une_copie

head -c 1000 "$2" > /tmp/abimee.zip
if MAJ3_ZIP=/tmp/abimee.zip /bin/bash "$RACINE/install.sh"; then non "archive abîmée refusée"; fi
est_version "$VERSION" || non "appli intacte après une archive abîmée"
une_copie || non "toujours ouverte après une archive abîmée"
[ -z "$(find /Applications -maxdepth 1 -name '.maj3*' -o -maxdepth 1 -name '*ancienne*')" ] || non "rien ne traîne dans Applications"

"$BIN" --quitter
attendre 15 "fermée par --quitter" aucune_copie
