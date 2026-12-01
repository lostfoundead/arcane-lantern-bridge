#!/bin/bash
# Builds "Arcane Lantern Bridge.app" from Sources/main.swift and runner.sh. The camera kits are downloaded by the app itself.
#   ./build.sh            (needs the Xcode Command Line Tools)
#   ./build.sh --ready    also replaces the ready-made copy at the top of the project (maintainer only, before a release)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HERE/build/Arcane Lantern Bridge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target arm64-apple-macos13 "$HERE/Sources/main.swift" -o "$APP/Contents/MacOS/ArcaneLanternBridge"
cp "$HERE/runner.sh" "$HERE/reconnect_test.py" "$HERE/kit_check.py" "$HERE/kit_modes.py" "$HERE/kit_probe.py" "$APP/Contents/Resources/"
# The app icon (concept C, the open-gate frame), drawn by icon/make_icons.swift. Remade only if it is missing.
if [ ! -f "$HERE/icon/AppIcon.icns" ]; then
  swiftc -O "$HERE/icon/make_icons.swift" -o "$HERE/icon/make_icons"
  "$HERE/icon/make_icons" icon C "$HERE/icon/AppIcon.iconset"
  iconutil -c icns "$HERE/icon/AppIcon.iconset" -o "$HERE/icon/AppIcon.icns"
fi
cp "$HERE/icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Arcane Lantern Bridge</string>
  <key>CFBundleDisplayName</key><string>Arcane Lantern Bridge</string>
  <key>CFBundleIdentifier</key><string>local.arcanelanternbridge</string>
  <key>CFBundleExecutable</key><string>ArcaneLanternBridge</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.4.0</string>
  <key>CFBundleVersion</key><string>11</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo "Built: $APP"
if [ "${1:-}" = "--ready" ]; then
  READY="$HERE/Arcane Lantern Bridge.app"
  rm -rf "${READY:?}"
  ditto "$APP" "$READY"
  echo "Ready-made copy replaced: $READY"
fi
