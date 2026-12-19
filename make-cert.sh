#!/bin/bash
# Creates a "MacGestures Dev" code-signing certificate in your login keychain and trusts it for
# code signing (one time). install.sh signs every build with it, so macOS keeps recognising
# MacGestures after rebuilds and its permissions (Accessibility, Screen Recording) stick.
# It's only for signing this app on this Mac. To remove it later: open Keychain Access,
# search "MacGestures Dev", and delete the certificate and its key.
set -e

NAME="MacGestures Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
OPENSSL=/usr/bin/openssl     # Apple's own, whose output the keychain can import

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 1. Create it, if it doesn't exist yet
if ! security find-identity -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
    echo "Creating the \"$NAME\" signing certificate..."
    "$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
        -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -subj "/CN=$NAME" \
        -addext "basicConstraints=critical,CA:false" \
        -addext "keyUsage=critical,digitalSignature" \
        -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null
    "$OPENSSL" pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
        -out "$TMP/identity.p12" -passout pass:macgestures
    # -T lets codesign use the key without asking every time
    security import "$TMP/identity.p12" -k "$KEYCHAIN" -P macgestures -T /usr/bin/codesign
fi

# 2. Trust it for code signing, if it isn't trusted yet. Without this, macOS doesn't link
#    permissions to the signature. macOS asks for your password to allow this change.
if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
    echo "Trusting \"$NAME\" for code signing (macOS will ask for your password)..."
    security find-certificate -c "$NAME" -p "$KEYCHAIN" > "$TMP/cert.pem"
    security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"
fi

if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
    echo "\"$NAME\" is ready and trusted."
else
    echo "\"$NAME\" exists but still isn't trusted." >&2
    exit 1
fi
