#!/bin/bash
# Ouvre la version de démonstration (DEMO=1 ./compiler.sh) et photographie sa fenêtre. L'image est écrite en base64 dans la sortie.
set -euo pipefail
cd "$(dirname "$0")/.."
D="$(mktemp -d)"
MAJ3_ESSAI="$D" "build/MAJ 3 Clics.app/Contents/MacOS/MAJ 3 Clics" & P=$!
trap 'kill $P 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do grep -q "Homebrew : git" "$D/journal.txt" 2>/dev/null && break; sleep 1; done
kill -0 $P || { echo "ÉCHEC : l'appli s'est arrêtée"; exit 1; }
[ -f "$D/journal.txt" ] || { echo "ÉCHEC : la recherche n'a pas commencé"; sample $P 1 2>/dev/null | sed 's/^[ +!:|]*//' | head -400; exit 1; }
sleep 20
cat "$D/journal.txt"
cat > "$D/id.swift" <<'S'
import CoreGraphics
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] where w["kCGWindowOwnerPID"] as? Int == Int(CommandLine.arguments[1]) && w["kCGWindowLayer"] as? Int == 0 { print(w["kCGWindowNumber"]!); break }
S
W="$(swift "$D/id.swift" $P)"
[ -n "$W" ] || { echo "ÉCHEC : pas de fenêtre à l'écran"; exit 1; }
screencapture -x -l "$W" "$D/f.png" || screencapture -x "$D/f.png" || { echo "Pas de photo possible ici"; exit 0; }
sips -g pixelWidth -g pixelHeight "$D/f.png"
echo "IMAGE-DEBUT"; base64 -b 2000 -i "$D/f.png"; echo "IMAGE-FIN"
