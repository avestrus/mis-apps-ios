#!/bin/bash
# Uso: scripts/screenshot.sh <App>   Genera build/<App>.png en el simulador.
set -euo pipefail
app="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build"
cd "$root/apps/$app"
udid=$(xcrun simctl list devices available -j | jq -r '[.devices[][] | select(.name == "iPhone Duo")][0].udid // empty')
[ -n "$udid" ] || { echo "No hay simulador de iPhone Duo"; exit 1; }
xcodebuild -project "$app.xcodeproj" -scheme "$app" -configuration Debug \
  -destination "id=$udid" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO build
bundle="$out/dd/Build/Products/Debug-iphonesimulator/$app.app"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$bundle"
xcrun simctl launch "$udid" "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Info.plist")"
sleep 8
xcrun simctl io "$udid" screenshot "$out/$app.png"
