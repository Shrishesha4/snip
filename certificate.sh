#!/bin/bash
# Makes a certificate for signing Snip on this Mac, once. With it every build counts as the same app, so macOS keeps the
# screen recording permission. It lives in its own keychain and isn't an Apple developer certificate.
set -euo pipefail
umask 077
own="$HOME/Library/Application Support/snip-signing"
if [ -e "$own" ]; then echo "There is one already: $own"; exit 1; fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$own"
/usr/bin/openssl rand -hex 24 > "$own/password"
password=$(cat "$own/password")
keychain="$own/snip.keychain-db"

cat > "$work/config" <<'CONFIG'
[req]
distinguished_name = name
x509_extensions = use
prompt = no
[name]
CN = Snip on this Mac
[use]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIG
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/config" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/both.p12" -passout "pass:$password"

security create-keychain -p "$password" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/both.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null 2>&1
/usr/bin/openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' > "$own/certificate"
echo "Made $own. Keep that folder private. ./build.sh uses it from now on."
