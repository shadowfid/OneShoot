#!/bin/zsh
# Compile OneShoot et assemble dist/OneShoot.app (ou OneShoot.app dans le dossier ONESHOOT_OUT).
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --product OneShoot
BIN="$(swift build -c release --show-bin-path)/OneShoot"
OUT="${ONESHOOT_OUT:-dist}"
mkdir -p "$OUT"
FINAL="${OUT:A}/OneShoot.app"
# Assemblée à part, puis mise en place d'un coup.
APP="${OUT:A}/.nouvelle/OneShoot.app"

rm -rf "${APP:h}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OneShoot"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f Resources/AppIcon.icns ]]; then
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  swift scripts/make-icon.swift "$ICONSET"
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
fi
cp -R Resources/olorun-logo.png Resources/fr.lproj Resources/en.lproj LICENSE "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Certificat Apple s'il est là, sinon le certificat local (scripts/make-certificate.sh), sinon signature « ad hoc ».
source scripts/sign.sh
IDENTITY="$APPLE_ID"
[[ -n "$IDENTITY" ]] || IDENTITY="$(security find-identity -p codesigning | awk '/"OneShoot Signature locale"/ { print $2; exit }')"
sign_app "$APP" "${IDENTITY:--}"
# Remplacer une app ouverte la prive de l'autorisation d'enregistrer l'écran : macOS ne la reconnaît plus.
if pgrep -qf "^$FINAL/"; then
  echo "OneShoot est ouverte depuis ce dossier. Quittez-la (⌘Q), puis relancez cette commande." >&2
  exit 1
fi
rm -rf "$FINAL"
mv "$APP" "$FINAL"
rmdir "${APP:h}"
echo "OK : $FINAL"
