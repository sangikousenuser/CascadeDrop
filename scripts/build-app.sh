#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="debug"
SHOULD_RUN=false
INSTALL_DIR=""

for arg in "$@"; do
    case "$arg" in
        --release) CONFIG="release" ;;
        --run) SHOULD_RUN=true ;;
        --install) INSTALL_DIR="/Applications" ;;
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

# Avoid placing the runnable .app inside TCC-protected folders (Desktop/Documents/Downloads),
# which would otherwise trigger a folder-access prompt during Accessibility drag-and-drop.
if [[ -z "$INSTALL_DIR" ]]; then
    case "$ROOT_DIR" in
        "$HOME/Desktop"*|"$HOME/Documents"*|"$HOME/Downloads"*)
            INSTALL_DIR="$HOME/Applications"
            mkdir -p "$INSTALL_DIR"
            ;;
        *)
            INSTALL_DIR="$ROOT_DIR/build"
            mkdir -p "$INSTALL_DIR"
            ;;
    esac
fi

APP_PATH="$INSTALL_DIR/CascadeDrop.app"
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS"

cp "$BIN_PATH" "$APP_PATH/Contents/MacOS/CascadeDrop"
chmod +x "$APP_PATH/Contents/MacOS/CascadeDrop"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"

# Ad-hoc local bundle seal (no Apple Developer certificate required).
codesign --force --deep --sign - --identifier com.cascadedrop.app "$APP_PATH"

echo "Built: $APP_PATH"
if [[ "$SHOULD_RUN" == true ]]; then
    pkill -x CascadeDrop 2>/dev/null || true
    sleep 0.2
    echo "Launching $APP_PATH..."
    open -n "$APP_PATH"
fi
