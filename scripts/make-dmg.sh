#!/bin/zsh
# Prépare le fichier à télécharger : dist/OneShoot.dmg, pour les Mac Apple Silicon et Intel.
# Signé avec le certificat Apple (Developer ID), puis validé par Apple : il s'ouvre sans blocage sur les autres Mac.
# Une fois par Mac : xcrun notarytool store-credentials OneShoot
# ONESHOOT_ADHOC=1 signe sans certificat ni validation, pour un essai seulement.
set -euo pipefail
cd "${0:A:h}/.."
source scripts/sign.sh
PROFILE="OneShoot"
if [[ -n "${ONESHOOT_ADHOC:-}" ]]; then IDENTITY="-"; else
  IDENTITY="$APPLE_ID"
  [[ -n "$IDENTITY" ]] || { echo "Il manque le certificat « Developer ID Application », ou l'équipe dans Updater.swift." >&2; exit 1 }
  xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 || { echo "Il manque l'accès à la validation d'Apple. Lancez : xcrun notarytool store-credentials $PROFILE" >&2; exit 1 }
fi
# Envoie un fichier à Apple et attend sa réponse ; un refus arrête tout.
approve() {
  local answer id
  answer="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --timeout 30m --output-format json)"
  [[ "$(plutil -extract status raw - <<< "$answer")" == Accepted ]] && return 0
  id="$(plutil -extract id raw - <<< "$answer")" && xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2 || true
  echo "Apple n'a pas validé $1." >&2
  exit 1
}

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
STAMP=--timestamp
[[ "$IDENTITY" != "-" ]] || STAMP=--timestamp=none
sign_app "$APP" "$IDENTITY" "$STAMP"
codesign --verify --strict "$APP"
if [[ "$IDENTITY" != "-" ]]; then
  # L'app d'abord, puis le disque : chacun porte sa validation, lisible même sans Internet.
  ditto -c -k --keepParent "$APP" "$STAGE/OneShoot.zip"
  approve "$STAGE/OneShoot.zip"
  xcrun stapler staple -q "$APP"
fi

ln -s /Applications "$STAGE/disque/Applications"
hdiutil create -quiet -volname OneShoot -srcfolder "$STAGE/disque" -format UDZO "$STAGE/OneShoot.dmg"
if [[ "$IDENTITY" != "-" ]]; then
  codesign --force --timestamp --sign "$IDENTITY" "$STAGE/OneShoot.dmg"
  approve "$STAGE/OneShoot.dmg"
  xcrun stapler staple -q "$STAGE/OneShoot.dmg"
  spctl --assess --type execute "$APP"
fi
mv -f "$STAGE/OneShoot.dmg" dist/OneShoot.dmg
echo "OK : $PWD/dist/OneShoot.dmg"
