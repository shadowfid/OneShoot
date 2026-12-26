#!/bin/zsh
# Lance les tests. Sans Xcode, SwiftPM ne trouve pas seul les macros de Swift Testing.
set -euo pipefail
cd "${0:A:h}/.."
DEV="$(xcode-select -p)"
EXTRA=()
if [[ -d "$DEV/usr/lib/swift/host/plugins/testing" ]]; then
  EXTRA=(-Xswiftc -plugin-path -Xswiftc "$DEV/usr/lib/swift/host/plugins/testing")
fi
# Dossier à part : les tests et build-app.sh peuvent tourner en même temps.
swift test --scratch-path .build/tests "${EXTRA[@]}" "$@"
