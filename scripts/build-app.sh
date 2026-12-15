#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="debug"
SHOULD_RUN=false

for arg in "$@"; do
    case "$arg" in
        --release) CONFIG="release" ;;
        --run) SHOULD_RUN=true ;;
    esac
done

echo "Building CascadeDrop ($CONFIG)..."
if [[ "$CONFIG" == "release" ]]; then
    swift build -c release --package-path "$ROOT_DIR"
    BIN_PATH="$ROOT_DIR/.build/release/CascadeDrop"
else
    swift build --package-path "$ROOT_DIR"
    BIN_PATH="$ROOT_DIR/.build/debug/CascadeDrop"
fi

APP_PATH="$ROOT_DIR/build/CascadeDrop.app"
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS"

cp "$BIN_PATH" "$APP_PATH/Contents/MacOS/CascadeDrop"
chmod +x "$APP_PATH/Contents/MacOS/CascadeDrop"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"

# Ad-hoc local bundle seal (no Apple Developer certificate required).
# Without this, Apple Silicon's linker-signed binary fails bundle validation
# and macOS System Settings rejects drag-and-drop into Accessibility.
codesign --force --deep --sign - --identifier com.cascadedrop.app "$APP_PATH"

echo "Built: $APP_PATH"
if [[ "$SHOULD_RUN" == true ]]; then
    echo "Launching $APP_PATH..."
    open -n "$APP_PATH"
fi
