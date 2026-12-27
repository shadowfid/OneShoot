# Choix de la signature, commun à build-app.sh et make-dmg.sh. À lire avec « source », depuis la racine du dépôt.
# Équipe Apple de OneShoot, la même que dans Updater.swift. Vide : pas encore de signature Apple.
TEAM="$(sed -n 's/.*static let team = "\([A-Z0-9]*\)".*/\1/p' Sources/OneShoot/Updater.swift)"
APPLE_ID=""
[[ -z "$TEAM" ]] || APPLE_ID="$(security find-identity -v -p codesigning | awk -v t="($TEAM)" '/"Developer ID Application: / && index($0, t) { print $2; exit }')"

# Signe une app. Avec le certificat Apple, l'exécution est protégée et le micro déclaré, comme Apple le demande.
# $1 : l'app ; $2 : l'empreinte, ou « - » ; $3 : --timestamp pour une version à publier.
sign_app() {
  if [[ "$2" == "$APPLE_ID" || -n "${ONESHOOT_RUNTIME:-}" ]]; then
    codesign --force --options runtime --entitlements Resources/OneShoot.entitlements "${3:---timestamp=none}" --sign "$2" "$1"
  else
    codesign --force --sign "$2" "$1"
  fi
}
