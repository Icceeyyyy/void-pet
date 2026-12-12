#!/bin/bash
# Makes a code-signing certificate called "Void Local Signing", once, in a keychain of its own on this Mac.
#
# Why: build.sh signs Void.app with it when it's there. macOS then sees every new build as the same app, so the
# permissions you gave Void (Accessibility for Translate, and the rest) carry over to the next build. Without it,
# each build gets an ad-hoc signature that macOS treats as a different app, and you have to allow Void again.
#
# The certificate is self-signed, names nothing but "Void Local Signing", and never leaves this Mac: the downloads
# made by package.sh are signed ad-hoc as before. It lives in its own keychain (no password; only codesign may use
# the key) rather than the login keychain, where codesign would have to ask for your password in a window, which
# scripts and Claude Code can't show.
#   tools/local-signing.sh           make it (does nothing if it's already there)
#   tools/local-signing.sh --check   say whether it's there
set -euo pipefail

NAME="Void Local Signing"
KC="$HOME/Library/Keychains/void-local-signing.keychain-db"

if [ -f "$KC" ] && security find-certificate -c "$NAME" "$KC" >/dev/null 2>&1; then
  echo "\"$NAME\" is ready ($KC)."
  exit 0
fi
if [ "${1:-}" = "--check" ]; then
  echo "No \"$NAME\" certificate yet: run tools/local-signing.sh to make one."
  exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/cert.cnf" <<EOF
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
subjectKeyIdentifier = hash
EOF

# macOS's own LibreSSL: its .p12 files are the kind the keychain imports.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
PASS=$(/usr/bin/openssl rand -hex 16)          # only protects the file on its way into the keychain
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$WORK/identity.p12" -passout "pass:$PASS"

[ -f "$KC" ] || security create-keychain -p "" "$KC"
security set-keychain-settings "$KC"           # never locks by itself
security unlock-keychain -p "" "$KC"
security import "$WORK/identity.p12" -k "$KC" -P "$PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$KC" >/dev/null 2>&1 || true
echo "Made \"$NAME\" ($KC). build.sh signs with it from now on."
