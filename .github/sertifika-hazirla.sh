#!/bin/bash
# Kendi sertifikamızı geçici bir anahtarlığa koyar ve kimliğini yazar. Girdi: $CERT (base64 .p12)
set -euo pipefail
T="${RUNNER_TEMP:?}"; K="$T/kendi.keychain-db"; KP=$(uuidgen)
base64 -D <<< "$CERT" > "$T/kendi.p12"
security create-keychain -p "$KP" "$K"; security set-keychain-settings -lut 3600 "$K"; security unlock-keychain -p "$KP" "$K"
security import "$T/kendi.p12" -k "$K" -P centik -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KP" "$K" > /dev/null
security list-keychains -d user -s "$K" login.keychain-db
unlink "$T/kendi.p12"
# Kendi ürettiğimiz sertifikaya macOS güvenmez, bu yüzden "-v" ile listelenmez. İmza için gerekmez.
ID=$(security find-identity -p codesigning "$K" | awk '/Uyy Centugum/ { print $2; exit }')
[[ -n "$ID" ]] || { echo "Sertifika okunamadı." >&2; exit 1; }
echo "$ID"
