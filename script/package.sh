#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
CONFIG="${1:-release}"
swift build -c "$CONFIG" --product OneLedger -Xswiftc -file-prefix-map -Xswiftc "$ROOT=." -Xswiftc -debug-prefix-map -Xswiftc "$ROOT=."
BIN="$(swift build -c "$CONFIG" --show-bin-path)/OneLedger"
APP="$ROOT/dist/OneLedger.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ROOT/.local/OneLedger.iconset"
swift "$ROOT/script/generate_icon.swift" "$ROOT/.local/OneLedger.iconset"
iconutil -c icns "$ROOT/.local/OneLedger.iconset" -o "$ROOT/.local/OneLedger.icns"
cp "$BIN" "$APP/Contents/MacOS/OneLedger"
if [[ "$CONFIG" == "release" ]]; then xcrun strip -S "$APP/Contents/MacOS/OneLedger"; fi
cp "$ROOT/.local/OneLedger.icns" "$APP/Contents/Resources/OneLedger.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>OneLedger</string>
<key>CFBundleIdentifier</key><string>app.oneledger.mac</string>
<key>CFBundleName</key><string>OneLedger</string>
<key>CFBundleDisplayName</key><string>OneLedger</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleIconFile</key><string>OneLedger.icns</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "$APP"
