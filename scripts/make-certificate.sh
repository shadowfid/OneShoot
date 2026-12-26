#!/bin/zsh
# Crée, une seule fois par Mac, un certificat local pour signer OneShoot.
# Avec une signature fixe, macOS garde l'autorisation d'enregistrer l'écran d'une version à l'autre.
# La clé reste dans le trousseau de session ; le certificat n'est déclaré « de confiance » nulle part.
set -euo pipefail
NAME="OneShoot Signature locale"

if security find-identity -p codesigning | grep -qF "\"$NAME\""; then
  echo "Le certificat « $NAME » existe déjà."
  exit 0
fi

DIR="$(mktemp -d)"
trap 'rm -rf "$DIR"' EXIT
umask 077
cat > "$DIR/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$DIR/cert.conf" -keyout "$DIR/key.pem" -out "$DIR/cert.pem" 2>/dev/null
export P12_PASS="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl pkcs12 -export -inkey "$DIR/key.pem" -in "$DIR/cert.pem" -name "$NAME" -out "$DIR/id.p12" -passout env:P12_PASS
# Seul codesign est autorisé à se servir de la clé.
security import "$DIR/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$P12_PASS" -T /usr/bin/codesign
echo "Certificat « $NAME » créé."
