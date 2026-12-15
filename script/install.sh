#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/dist/OneLedger.app"
test -x "$APP/Contents/MacOS/OneLedger" || { echo 'Run script/package.sh release first.' >&2; exit 1; }
codesign --verify --strict "$APP"
mkdir -p "$HOME/Applications"
TARGET="$HOME/Applications/OneLedger.app"
if [ -e "$TARGET" ]; then
  ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$TARGET/Contents/Info.plist")
  [ "$ID" = app.oneledger.mac ] || { echo 'An unrelated application uses this name; installation stopped.' >&2; exit 1; }
  BACKUP="$ROOT/.local/PreviousInstall-$(date +%Y%m%d-%H%M%S).app"
  mv "$TARGET" "$BACKUP"
fi
pkill -x OneLedger >/dev/null 2>&1 || true
ditto "$APP" "$TARGET"
codesign --verify --strict "$TARGET"
open -n "$TARGET"
echo "Installed: $TARGET"
