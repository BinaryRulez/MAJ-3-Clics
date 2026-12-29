#!/bin/bash
# Installe ou met à jour MAJ 3 Clics sur Mac (macOS 26 ou plus récent), sans sudo :
#   curl -fsSL https://raw.githubusercontent.com/BinaryRulez/MAJ-3-Clics/main/install.sh | bash
# L'ancienne version part à la corbeille, les réglages sont conservés. Version Windows : install.ps1.
set -euo pipefail

DEPOT="https://github.com/BinaryRulez/MAJ-3-Clics"
APP_NAME="MAJ 3 Clics"
BUNDLE_ID="fr.maj3clics.mac"
ZIP="MAJ-3-Clics-Mac.zip"
# Pour les essais : MAJ3_ZIP installe cette archive au lieu de la version publiée, MAJ3_DOSSIER installe ailleurs sans ouvrir l'appli.
DOSSIER="${MAJ3_DOSSIER:-/Applications}"
APP_DIR="$DOSSIER/$APP_NAME.app"
TMP=""
STAGED=""

echec() { printf '❌ %s\n' "$@" >&2; exit 1; }
nettoyer() {
  if [ -n "$TMP" ]; then rm -rf "$TMP"; fi
  if [ -n "$STAGED" ]; then rm -rf "$STAGED"; fi
}
version_de() { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist" 2>/dev/null; }

# 0 : ouverte, 1 : fermée, autre : impossible à savoir.
ouverte() {
  local r=0
  /usr/bin/pgrep -f "$APP_DIR/Contents/MacOS/" >/dev/null 2>&1 || r=$?
  return $r
}

telecharger() {
  if [ -n "${MAJ3_ZIP:-}" ]; then cp "$MAJ3_ZIP" "$TMP/$ZIP"; return; fi
  echo "▶︎ Recherche de la dernière version…"
  # Le dépôt contient aussi la version Windows : seules les étiquettes « mac-v1.2.3 » comptent.
  curl -fsSL "$DEPOT.git/info/refs?service=git-upload-pack" -o "$TMP/etiquettes" || echec "GitHub ne répond pas. Vérifie ta connexion, puis relance."
  local v ok=""
  for v in $(LC_ALL=C grep -aoE 'refs/tags/mac-v[0-9]+\.[0-9]+\.[0-9]+$' "$TMP/etiquettes" | sed 's|refs/tags/mac-v||' | sort -t. -k1,1nr -k2,2nr -k3,3nr); do
    if curl -fsSL "$DEPOT/releases/download/mac-v$v/SHA256SUMS.txt" -o "$TMP/SHA256SUMS.txt" 2>/dev/null; then ok="$v"; break; fi
  done
  [ -n "$ok" ] || echec "Aucune version Mac trouvée sur $DEPOT/releases"
  echo "▶︎ Téléchargement de $APP_NAME ${ok}…"
  curl -fsSL "$DEPOT/releases/download/mac-v$ok/$ZIP" -o "$TMP/$ZIP" || echec "Téléchargement impossible. Rien n'a été installé."
  (cd "$TMP" && grep "  $ZIP\$" SHA256SUMS.txt > attendu && /usr/bin/shasum -a 256 -c attendu >/dev/null 2>&1) || echec "Fichier abîmé pendant le téléchargement. Rien n'a été installé."
}

fermer() {
  local etat=0
  ouverte || etat=$?
  [ "$etat" -le 1 ] || echec "Impossible de savoir si $APP_NAME est ouverte. Rien n'a été changé."
  [ "$etat" -eq 0 ] || return 0
  echo "▶︎ Fermeture de l'ancienne version…"
  # Demande polie, refusée pendant une opération. Depuis la 1.3, « quitter » laisse l'icône en haut : l'appli a sa propre commande.
  case "$1" in
    1.0.*|1.1.*|1.2.*|inconnue)
      /usr/bin/osascript -e "with timeout of 15 seconds" -e "if application id \"$BUNDLE_ID\" is running then tell application id \"$BUNDLE_ID\" to quit" -e "end timeout" >/dev/null 2>&1 || true ;;
    *) "$APP_DIR/Contents/MacOS/$APP_NAME" --quitter >/dev/null 2>&1 || true ;;
  esac
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    etat=0; ouverte || etat=$?
    [ "$etat" -ne 0 ] && break
    sleep 0.5
  done
  [ "$etat" -eq 1 ] || echec "$APP_NAME ne se ferme pas : une opération est peut-être en cours." \
    "Si elle affiche une question, choisis « La laisser finir »." "Attends la fin, puis relance. Rien n'a été changé."
}

installer() {
  [ "$(uname)" = "Darwin" ] || echec "Ce script est pour Mac. Sur Windows, dans PowerShell : irm https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/install.ps1 | iex"
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || echec "$APP_NAME demande macOS 26 ou plus récent. Ce Mac a macOS $(sw_vers -productVersion)."

  trap nettoyer EXIT
  TMP="$(mktemp -d)"
  telecharger
  /usr/bin/ditto -x -k "$TMP/$ZIP" "$TMP/contenu" || echec "Archive illisible. Rien n'a été installé."
  local neuve="$TMP/contenu/$APP_NAME.app" version ancienne_version="" ancienne=""
  /usr/bin/codesign --verify --deep --strict "$neuve" 2>/dev/null || echec "Appli abîmée. Rien n'a été installé."
  version="$(version_de "$neuve")"

  if [ -e "$APP_DIR" ]; then ancienne_version="$(version_de "$APP_DIR" || echo inconnue)"; fi
  if [ -z "$ancienne_version" ]; then echo "▶︎ Première installation de $APP_NAME $version"
  elif [ "$ancienne_version" = "$version" ]; then echo "▶︎ $APP_NAME $version est déjà installé : réinstallation"
  else echo "▶︎ Mise à jour de $APP_NAME : $ancienne_version → $version"; fi

  fermer "$ancienne_version"

  STAGED="$DOSSIER/.maj3-nouvelle-$$.app"
  /usr/bin/ditto "$neuve" "$STAGED" || echec "Impossible d'écrire dans $DOSSIER. Rien n'a été changé."
  if [ -e "$APP_DIR" ] || [ -L "$APP_DIR" ]; then
    ancienne="$DOSSIER/$APP_NAME (ancienne $(date +%Y-%m-%d-%H%M%S)).app"
    mv "$APP_DIR" "$ancienne" || echec "macOS refuse de remplacer l'appli. Rien n'a été changé." \
      "Autorise Terminal dans Réglages, Confidentialité et sécurité, Gestion des apps."
  fi
  if ! mv "$STAGED" "$APP_DIR"; then
    if [ -n "$ancienne" ]; then mv "$ancienne" "$APP_DIR"; fi
    echec "Installation impossible, l'ancienne version est remise."
  fi
  STAGED=""
  if [ -n "$ancienne" ]; then
    if /usr/bin/trash "$ancienne" >/dev/null 2>&1; then echo "   L'ancienne version est dans la corbeille."
    else echo "   L'ancienne version est gardée ici : $ancienne"; fi
  fi

  if [ -z "${MAJ3_DOSSIER:-}" ]; then open "$APP_DIR" || echo "   Ouvre-la depuis le dossier Applications."; fi
  echo ""
  if [ -n "$ancienne_version" ] && [ "$ancienne_version" != "$version" ]; then
    echo "✅ Mise à jour terminée ($ancienne_version → $version). Tes réglages sont conservés."
  else
    echo "✅ $APP_NAME $version est installé. Son icône est en haut à droite de ton écran."
    echo "   Il se lance avec le Mac : tu peux le couper dans son onglet Réglages."
  fi
}

# Tout est dans une fonction : un téléchargement coupé en route n'exécute rien.
installer
