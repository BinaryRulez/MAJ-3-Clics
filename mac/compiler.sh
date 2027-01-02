#!/bin/sh
# Construit « MAJ 3 Clics.app » dans build/. Demande les outils en ligne de commande d'Apple (xcode-select --install).
#   ARCHS="arm64 x86_64" ./compiler.sh   puces Apple et Intel dans la même appli (par défaut : la puce de ce Mac)
#   VERSION=0.0.1 ./compiler.sh          autre numéro de version, pour essayer la mise à jour
#   DEMO=1 ./compiler.sh                 mises à jour fictives, pour regarder les écrans sans rien installer
set -eu
cd "$(dirname "$0")"
A="build/MAJ 3 Clics.app"
rm -rf build; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources" build/puces
# Toutes les puces en même temps.
T=""
for P in ${ARCHS:-$(uname -m)}; do
  swiftc -O -swift-version 5 ${DEMO:+-D DEMO} -target "$P-apple-macos26.0" Sources/Core/*.swift Sources/Mac/*.swift -o "build/puces/$P" & T="$T $!"
done
for X in $T; do wait "$X"; done
lipo -create build/puces/* -output "$A/Contents/MacOS/MAJ 3 Clics"
rm -rf build/puces
cp Resources/Info.plist "$A/Contents/"; cp Resources/AppIcon.icns Resources/askpass.sh "$A/Contents/Resources/"
if [ -n "${VERSION:-}" ]; then /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$A/Contents/Info.plist"; fi
chmod 755 "$A/Contents/Resources/askpass.sh"
codesign --force --sign - "$A"
codesign --verify --strict "$A" && echo "Prête : $A"
