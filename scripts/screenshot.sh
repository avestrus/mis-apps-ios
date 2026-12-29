#!/bin/bash
# Uso: scripts/screenshot.sh <App>   Genera build/<App>-<nombre>.png en el simulador.
# apps/<App>/screenshots.txt (opcional): en cada línea, un nombre y los argumentos de arranque.
set -euo pipefail
app="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build"
cd "$root/apps/$app"
udid=$(xcrun simctl list devices available -j | jq -r '[.devices[][] | select(.name == "iPhone Duo")][0].udid // empty')
[ -n "$udid" ] || { echo "No hay simulador de iPhone Duo"; exit 1; }
xcrun simctl boot "$udid" || true
xcodebuild -quiet -project "$app.xcodeproj" -scheme "$app" -configuration Debug \
  -destination "id=$udid" -derivedDataPath "$out/dd" build
bundle="$out/dd/Build/Products/Debug-iphonesimulator/$app.app"
id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Info.plist")
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$bundle"
xcrun simctl privacy "$udid" grant calendar "$id" || true
espera=12
while read -r name args; do
  [ -n "$name" ] || continue
  # shellcheck disable=SC2086
  xcrun simctl launch --terminate-running-process "$udid" "$id" $args
  sleep $espera; espera=5
  # El iPhone Duo tiene dos pantallas: 1 = exterior, 3 = interior.
  xcrun simctl io "$udid" screenshot --display=1 "$out/$app-$name.png"
  xcrun simctl io "$udid" screenshot --display=3 "$out/$app-$name-interior.png" || true
done < <(cat screenshots.txt 2>/dev/null || echo inicio)
