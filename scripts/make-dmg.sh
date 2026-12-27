#!/bin/zsh
# Prépare le fichier à télécharger : dist/OneShoot.dmg, pour les Mac Apple Silicon et Intel.
# ONESHOOT_ADHOC=1 signe sans certificat, pour un essai seulement.
set -euo pipefail
cd "${0:A:h}/.."
NAME="OneShoot Signature locale"

# Les deux fabrications n'ont rien en commun : elles vont ensemble.
swift build -c release --product OneShoot --triple arm64-apple-macosx14.0 --scratch-path .build/arm & ARM=$!
swift build -c release --product OneShoot --triple x86_64-apple-macosx14.0 --scratch-path .build/intel & INTEL=$!
wait $ARM; wait $INTEL
bin() { echo "$(swift build -c release --triple "$1" --scratch-path "$2" --show-bin-path)/OneShoot" }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/disque/OneShoot.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist
lipo -create "$(bin arm64-apple-macosx14.0 .build/arm)" "$(bin x86_64-apple-macosx14.0 .build/intel)" -output "$APP/Contents/MacOS/OneShoot"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/olorun-logo.png Resources/AppIcon.icns Resources/fr.lproj Resources/en.lproj LICENSE "$APP/Contents/Resources/"

# Toujours la même signature : macOS garde alors l'autorisation de capture d'une version à l'autre.
if [[ -n "${ONESHOOT_ADHOC:-}" ]]; then IDENTITY="-"; else
  IDENTITY="$(security find-identity -p codesigning | awk -v n="\"$NAME\"" 'index($0, n) { print $2; exit }')"
  [[ -n "$IDENTITY" ]] || { echo "Il manque le certificat. Lancez : scripts/make-certificate.sh" >&2; exit 1 }
fi
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"

ln -s /Applications "$STAGE/disque/Applications"
rm -f dist/OneShoot.dmg
hdiutil create -quiet -volname OneShoot -srcfolder "$STAGE/disque" -format UDZO dist/OneShoot.dmg
echo "OK : $PWD/dist/OneShoot.dmg"
