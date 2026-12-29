#!/bin/bash
# Uso: scripts/build-ipa.sh <App>   Genera build/<App>.ipa sin certificado (la firma SideStore).
set -euo pipefail
app="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build"
rm -rf "$out/Payload"
mkdir -p "$out/Payload"
cd "$root/apps/$app"
xcodegen generate
xcodebuild -quiet -project "$app.xcodeproj" -scheme "$app" -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$out/dd" \
  CODE_SIGNING_ALLOWED=NO build
cp -R "$out/dd/Build/Products/Release-iphoneos/$app.app" "$out/Payload/"
bundle="$out/Payload/$app.app"
# SideStore lee de la firma los permisos que debe pedir (por ejemplo, el App Group).
if [ -f "$app.entitlements" ]; then
  for ext in "$bundle"/PlugIns/*.appex "$bundle"; do
    [ -d "$ext" ] && codesign --force --sign - --entitlements "$app.entitlements" --generate-entitlement-der "$ext"
  done
fi
cd "$out"
rm -f "$app.ipa"
zip -qry "$app.ipa" Payload
rm -rf Payload
