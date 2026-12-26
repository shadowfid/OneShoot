#!/bin/zsh
# Compile OneShoot et assemble dist/OneShoot.app (signature locale « ad hoc »).
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --product OneShoot
BIN="$(swift build -c release --show-bin-path)/OneShoot"
FINAL="dist/OneShoot.app"
# Assemblée à part puis mise en place d'un coup : une version déjà ouverte continue de tourner.
APP="dist/.nouvelle/OneShoot.app"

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
cp Resources/olorun-logo.png "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
rm -rf "$FINAL"
mv "$APP" "$FINAL"
rmdir "${APP:h}"
echo "OK : $PWD/$FINAL"
