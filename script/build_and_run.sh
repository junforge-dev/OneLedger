#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-run}"
pkill -x OneLedger >/dev/null 2>&1 || true
CONFIG=release
if [ "$MODE" = --debug ]; then CONFIG=debug; fi
"$ROOT/script/package.sh" "$CONFIG"
APP="$ROOT/dist/OneLedger.app"
case "$MODE" in
  run) open -n "$APP" ;;
  --verify) open -n "$APP"; sleep 1; pgrep -x OneLedger ;;
  --debug) lldb -- "$APP/Contents/MacOS/OneLedger" ;;
  --logs) open -n "$APP"; /usr/bin/log stream --info --style compact --predicate 'process == "OneLedger"' ;;
  --telemetry) open -n "$APP"; /usr/bin/log stream --info --style compact --predicate 'subsystem == "app.oneledger.mac"' ;;
  *) echo 'Usage: build_and_run.sh [run|--verify|--debug|--logs|--telemetry]' >&2; exit 2 ;;
esac
