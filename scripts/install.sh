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

# Une seule installation à la fois : deux en même temps se partageraient les mêmes fichiers. Le verrou tombe avec le script.
zmodload zsh/system
mkdir -p .build && : >> .build/installation.verrou
if ! zsystem flock -t 0 .build/installation.verrou 2>/dev/null; then
  echo "Une installation de OneShoot est déjà en cours. Attendez qu'elle se termine."
  exit 1
fi

scripts/make-certificate.sh
# Fabriquée à part : l'app ouverte n'est pas touchée, et rien ne change si la fabrication échoue.
STAGE="$PWD/.build/install"
ONESHOOT_OUT="$STAGE" scripts/build-app.sh

# Fermée juste avant d'être remplacée, sinon macOS ne la reconnaît plus et redemande l'autorisation.
# Répété, car macOS ou l'utilisateur peut l'avoir rouverte entre-temps.
quit_app() {
  [[ -z "${ONESHOOT_DEST:-}" ]] || return 0
  for i in {1..50}; do
    pkill -x OneShoot || return 0
    sleep 0.2
  done
  echo "OneShoot ne se ferme pas. Quittez-la (⌘Q), puis relancez cette commande."
  exit 1
}

# Copiée et contrôlée à côté, puis mise en place d'un coup : macOS ne voit jamais une app à moitié copiée.
NEXT="$DEST/.OneShoot-nouvelle.app"
rm -rf "$NEXT"
ditto "$STAGE/OneShoot.app" "$NEXT"
codesign --verify --strict "$NEXT"
quit_app
rm -rf "$APP"
mv "$NEXT" "$APP"
rm -rf "$STAGE"
echo "OneShoot est installée : $APP"
if [[ -z "${ONESHOOT_DEST:-}" ]]; then
  # Une seule copie par Mac : deux apps du même nom se confondent à l'ouverture.
  quit_app
  rm -rf dist/OneShoot.app
  # Ouverte trop vite après le remplacement, l'app est parfois refusée par macOS : on attend, et on réessaie.
  for i in {1..4}; do
    sleep 1.5
    open "$APP" 2>/dev/null || true
    sleep 1.5
    pgrep -x OneShoot >/dev/null && exit 0
  done
  echo "OneShoot est installée, mais macOS ne l'a pas ouverte. Ouvrez-la depuis le dossier Applications."
fi
