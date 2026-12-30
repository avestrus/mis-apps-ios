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
  # Una captura casi vacía pesa muy poco: se espera más y, si sigue así, se mira qué hace la app.
  for intento in 1 2 3; do
    xcrun simctl io "$udid" screenshot --display=1 "$out/prueba.png" 2>/dev/null
    [ "$(stat -f %z "$out/prueba.png")" -lt 200000 ] || break
    echo "$name: pantalla vacía, intento $intento"
    if [ "$intento" = 3 ]; then sample "$app" 2 2>/dev/null | grep -A60 'Call graph' | cut -c1-200 || true; else sleep 12; fi
  done
  rm -f "$out/prueba.png"
  # El iPhone Duo tiene dos pantallas: 1 = exterior, 3 = interior.
  xcrun simctl io "$udid" screenshot --display=1 "$out/$app-$name.png"
  xcrun simctl io "$udid" screenshot --display=3 "$out/$app-$name-interior.png" || true
  if xcrun simctl spawn "$udid" launchctl list | grep "$id" >/dev/null; then echo "$name: la app sigue abierta"; else echo "::warning::$name: la app se ha cerrado"; fi
done < <(cat screenshots.txt 2>/dev/null || echo inicio)

# Informes de fallo de la app, si los hay.
for f in ~/Library/Logs/DiagnosticReports/"$app"*.ips; do
  [ -f "$f" ] || continue
  echo "== $f"
  tail -n +2 "$f" | jq -r '.exception, .termination, .asi, (.lastExceptionBacktrace // .threads[.faultingThread // 0].frames)[0:25][]? | tostring' | cut -c1-300
done
