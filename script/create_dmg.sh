#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -m)" == arm64 ]] || { echo "Please build on Apple silicon." >&2; exit 1; }
./script/package.sh release
APP="dist/OneLedger.app"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
IMAGE="OneLedger-$VERSION-macOS-arm64.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto --norsrc --noextattr "$APP" "$STAGE/OneLedger.app"
codesign --verify --deep --strict "$STAGE/OneLedger.app"
ln -s /Applications "$STAGE/Applications"
cp "guides/quickstart.txt" "$STAGE/使用说明.txt"
hdiutil create -volname "OneLedger" -srcfolder "$STAGE" -ov -format UDZO "dist/$IMAGE"
hdiutil verify "dist/$IMAGE"
(cd dist && shasum -a 256 "$IMAGE" > SHA256SUMS.txt)
