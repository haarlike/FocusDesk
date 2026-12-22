#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="FocusDesk"
BUNDLE_ID="local.wl.FocusDesk"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_BINARY="$APP_MACOS/$APP_NAME"

cd "$ROOT_DIR"

swift build
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"
swift script/Stop.swift "$APP_BUNDLE"

bash script/assemble.sh "$BUILD_BINARY" "$(dirname "$BUILD_BINARY")/FocusDesk_FocusDesk.bundle" "$APP_BUNDLE"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  --demo) /usr/bin/open -n "$APP_BUNDLE" --args --demo "${2:-}" ;;
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--demo|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
