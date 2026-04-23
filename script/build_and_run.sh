#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="LottieConverter"
BUNDLE_ID="com.zhoujianping.LottieConverter"
EXTENSION_ID="com.zhoujianping.LottieConverter.FinderExtension"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA_PATH="$ROOT_DIR/.derivedData/codex-run"
CONFIGURATION="${CONFIGURATION:-Release}"
APP_BUNDLE="$DERIVED_DATA_PATH/Build/Products/$CONFIGURATION/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
INSTALL_DIR="$HOME/Applications"
INSTALLED_APP_BUNDLE="$INSTALL_DIR/$APP_NAME.app"
INSTALLED_EXTENSION="$INSTALLED_APP_BUNDLE/Contents/PlugIns/LottieFinderExtension.appex"

kill_running_app() {
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
}

build_app() {
  xcodebuild \
    -quiet \
    -project "$ROOT_DIR/LottieConverter.xcodeproj" \
    -scheme "$APP_NAME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    build
}

install_app() {
  mkdir -p "$INSTALL_DIR"
  /usr/bin/ditto "$APP_BUNDLE" "$INSTALLED_APP_BUNDLE"
}

register_finder_extension() {
  while IFS= read -r plugin_path; do
    [[ -n "$plugin_path" ]] || continue
    pluginkit -r "$plugin_path" >/dev/null 2>&1 || true
  done < <(pluginkit -m -A -D -vv -i "$EXTENSION_ID" | awk -F ' = ' '/Path = / { print $2 }')

  pluginkit -a "$INSTALLED_EXTENSION"
  pluginkit -e use -i "$EXTENSION_ID"
}

refresh_finder_extension() {
  killall pkd >/dev/null 2>&1 || true
  killall Finder >/dev/null 2>&1 || true
}

open_app() {
  /usr/bin/open -n "$INSTALLED_APP_BUNDLE"
}

usage() {
  echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
  echo "       CONFIGURATION=Debug $0 run   # build Debug if you do not need Finder extension loading" >&2
  exit 2
}

kill_running_app
build_app
install_app
register_finder_extension
refresh_finder_extension

case "$MODE" in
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
    sleep 2
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    usage
    ;;
esac
