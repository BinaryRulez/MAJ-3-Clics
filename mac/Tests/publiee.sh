#!/bin/bash
# publiee.sh <archive ancienne> : la commande du README, puis l'ancienne version qui se met à jour elle-même depuis GitHub.
set -euo pipefail
. "$(dirname "$0")/commun.sh"

curl -fsSL "https://raw.githubusercontent.com/${GITHUB_REPOSITORY:-BinaryRulez/MAJ-3-Clics}/${GITHUB_SHA:-main}/install.sh" | bash
attendre 30 "installée par la commande du README" une_copie
PUBLIEE="$(version)"; echo "Version publiée : $PUBLIEE"
"$BIN" --quitter; attendre 15 "fermée" aucune_copie

MAJ3_ZIP="$1" /bin/bash "$RACINE/install.sh"
est_version 0.0.1 || non "ancienne version installée"
attendre 30 "ancienne version ouverte" une_copie
sleep 5
"$BIN" --mettre-a-jour
attendre 120 "mise à jour vers $PUBLIEE" est_version "$PUBLIEE"
attendre 30 "rouverte toute seule" une_copie
sleep 5; une_copie || non "toujours ouverte, une seule fois"
codesign --verify --deep --strict "$APP" || non "signature intacte"
tail -5 "$HOME/Library/Logs/MAJ 3 Clics/journal.txt"

# Les applis Windows installées cherchent leurs mises à jour dans « releases/latest ».
case "$(curl -sI https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest | grep -i '^location:')" in
  */releases/tag/v*) ok "releases/latest reste la version Windows" ;;
  *) non "releases/latest n'est plus la version Windows" ;;
esac
