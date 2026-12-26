#!/bin/zsh
# Installe ou met à jour OneShoot sur ce Mac : certificat, fabrication, copie dans Applications, ouverture.
# Pour un essai sans toucher à Applications : ONESHOOT_DEST=/un/dossier scripts/install.sh
set -euo pipefail
cd "${0:A:h}/.."
DEST="${ONESHOOT_DEST:-/Applications}"
APP="$DEST/OneShoot.app"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Il manque les outils d'Apple. Lancez : xcode-select --install"
  exit 1
fi
if [[ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]]; then
  echo "OneShoot demande macOS 14 ou plus récent."
  exit 1
fi
if [[ -e "$APP" && "$(defaults read "$APP/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "local.oneshoot.app" ]]; then
  echo "Une autre app porte déjà ce nom : $APP. Rien n'a été remplacé."
  exit 1
fi

scripts/make-certificate.sh
# Compilée d'abord : si la compilation échoue, l'app ouverte n'est pas touchée.
swift build -c release --product OneShoot

# Fermée avant d'être remplacée, sinon macOS ne la reconnaît plus et redemande l'autorisation.
if [[ -z "${ONESHOOT_DEST:-}" ]] && pkill -x OneShoot; then
  for i in {1..50}; do pgrep -qx OneShoot || break; sleep 0.1; done
  if pgrep -qx OneShoot; then echo "OneShoot ne se ferme pas. Quittez-la (⌘Q), puis relancez cette commande."; exit 1; fi
fi
scripts/build-app.sh
rm -rf "$APP"
ditto dist/OneShoot.app "$APP"
echo "OneShoot est installée : $APP"
[[ -n "${ONESHOOT_DEST:-}" ]] || open "$APP"
