# Fonctions des essais sur un vrai Mac. Ils installent dans /Applications : à lancer sur une machine de test.
APP="/Applications/MAJ 3 Clics.app"
BIN="$APP/Contents/MacOS/MAJ 3 Clics"
RACINE="$(cd "$(dirname "$0")/../.." && pwd)"
ok() { echo "ok : $1"; }
non() { echo "ÉCHEC : $1"; tail -20 "$HOME/Library/Logs/MAJ 3 Clics/journal.txt" 2>/dev/null; exit 1; }
version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null; }
copies() { pgrep -f "$BIN" | wc -l | tr -d ' '; }
# attendre <secondes> <texte> <commande...>
attendre() {
  local n=$1 t=$2; shift 2
  while [ "$n" -gt 0 ]; do if "$@"; then ok "$t"; return; fi; sleep 1; n=$((n - 1)); done
  non "$t"
}
une_copie() { [ "$(copies)" = 1 ]; }
aucune_copie() { [ "$(copies)" = 0 ]; }
est_version() { [ "$(version)" = "$1" ]; }
