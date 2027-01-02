#!/bin/bash
# Met à jour pour de vrai un ancien Google Chrome avec le moteur de l'appli, puis l'ouvre.
# $1 : programme de test compilé, $2 : image disque officielle déjà téléchargée.
set -uo pipefail
URL=https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg
[ -s "$2" ] || { echo "::warning::Chrome non téléchargé, mise à jour réelle non testée"; exit 0; }
mnt=$(mktemp -d); app="$HOME/Applications/Google Chrome.app"; mkdir -p "$HOME/Applications"
hdiutil attach "$2" -nobrowse -readonly -noautoopen -mountpoint "$mnt" -quiet || exit 1
echo "--- Contrôle strict dans l'image disque, sans nettoyage :"; codesign --verify --deep --strict "$mnt/Google Chrome.app" 2>&1 && echo "accepté"
ditto "$mnt/Google Chrome.app" "$app"; hdiutil detach "$mnt" -force -quiet
# Le même Chrome sous un ancien numéro : une vraie ancienne version n'est plus distribuée.
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 100.0.0.0' -c 'Set :CFBundleVersion 1.0' "$app/Contents/Info.plist" || exit 1
"$1" remplacer "$URL" "$app" || exit 1
codesign --verify --deep --strict "$app" && spctl --assess --type execute "$app" || { echo "Chrome installé refusé par macOS"; exit 1; }
v=$("$app/Contents/MacOS/Google Chrome" --version); echo "$v"; [[ "$v" == *"Google Chrome 1"* && "$v" != *100.0.0.0* ]] || exit 1
open "$app" --args --no-first-run
for _ in $(seq 20); do sleep 1; pgrep -f "$app/Contents/MacOS/Google Chrome" >/dev/null && pgrep -f "Google Chrome Helper" >/dev/null && { echo "ok : Chrome s'ouvre"; pkill -f "$app"; exit 0; }; done
echo "Chrome ne s'ouvre pas"; exit 1
