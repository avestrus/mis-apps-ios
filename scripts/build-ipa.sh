#!/bin/bash
# Uso: scripts/build-ipa.sh <App>   Genera build/<App>.ipa sin firmar.
set -euo pipefail
app="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build"
mkdir -p "$out/Payload"
cd "$root/apps/$app"
xcodegen generate
xcodebuild -project "$app.xcodeproj" -scheme "$app" -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$out/dd" \
  CODE_SIGNING_ALLOWED=NO build
cp -R "$out/dd/Build/Products/Release-iphoneos/$app.app" "$out/Payload/"
cd "$out"
rm -f "$app.ipa"
zip -qry "$app.ipa" Payload
rm -rf Payload
