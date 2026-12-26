#!/bin/zsh
# Compile OneShoot et assemble dist/OneShoot.app (signature locale « ad hoc »).
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --product OneShoot
BIN="$(swift build -c release --show-bin-path)/OneShoot"
APP="dist/OneShoot.app"

rm -rf "$APP"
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
echo "OK : $PWD/$APP"
