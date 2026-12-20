#!/bin/bash
# Keep the signing material outside the checkout and never silently rotate it.
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:?Pass the absolute path to the staged local app}
keys="$HOME/Library/Application Support/PointAndYap/Signing"
if [[ ! -x "$keys/rcodesign" || ! -f "$keys/cert.pem" || ! -f "$keys/key.pem" ]]; then
    echo "Missing local signing identity. Restore it before rebuilding. See LOCAL.md." >&2
    exit 1
fi
test "$(stat -f %u "$keys/key.pem")" = "$(id -u)"
test "$(stat -f %Lp "$keys/key.pem")" = 600
openssl x509 -in "$keys/cert.pem" -noout -checkend 0
hash=$(openssl x509 -in "$keys/cert.pem" -outform DER | shasum -a 1 | awk '{print $1}')
expected="identifier \"local.pointandyap.feedback\" and certificate root = H\"$hash\""
installed="$HOME/Applications/Point and Yap Local.app"
if [[ -d "$installed" && "$installed" != "$app" ]]; then
    prior=$(codesign -dr - "$installed" 2>&1 | sed -n 's/^designated => //p')
    if [[ "$prior" != "$expected" ]]; then
        echo "Installed signing identity differs. Stopping to protect existing permission grants." >&2
        exit 1
    fi
fi
"$keys/rcodesign" sign --timestamp-url none --pem-file "$keys/key.pem" \
    --pem-file "$keys/cert.pem" -e Resources/PointAndYap.entitlements "$app"
codesign --verify --deep --strict -R="$expected" "$app"
test "$(codesign -dr - "$app" 2>&1 | sed -n 's/^designated => //p')" = "$expected"
