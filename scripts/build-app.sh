#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="debug"
SHOULD_RUN=false
UNIVERSAL=false
AUTO_SIGN=false
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
INSTALL_DIR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --release) CONFIG="release"; shift ;;
        --run) SHOULD_RUN=true; shift ;;
        --universal) UNIVERSAL=true; shift ;;
        --auto-sign) AUTO_SIGN=true; shift ;;
        --sign)
            SIGN_IDENTITY="$2"
            shift 2
            ;;
        --install) INSTALL_DIR="/Applications"; shift ;;
        --output-dir)
            INSTALL_DIR="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

echo "Building CascadeDrop ($CONFIG, universal=$UNIVERSAL)..."
BUILD_ARGS=(--package-path "$ROOT_DIR")
if [[ "$CONFIG" == "release" ]]; then
    BUILD_ARGS+=(-c release)
fi
if [[ "$UNIVERSAL" == true ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

swift build "${BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
BIN_PATH="$BIN_DIR/CascadeDrop"

# Avoid placing the runnable .app inside TCC-protected folders (Desktop/Documents/Downloads),
# which would otherwise trigger a folder-access prompt during Accessibility drag-and-drop.
if [[ -z "$INSTALL_DIR" ]]; then
    case "$ROOT_DIR" in
        "$HOME/Desktop"*|"$HOME/Documents"*|"$HOME/Downloads"*)
            INSTALL_DIR="$HOME/Applications"
            ;;
        *)
            INSTALL_DIR="$ROOT_DIR/build"
            ;;
    esac
fi

mkdir -p "$INSTALL_DIR"
APP_PATH="$INSTALL_DIR/CascadeDrop.app"
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"

cp "$BIN_PATH" "$APP_PATH/Contents/MacOS/CascadeDrop"
chmod +x "$APP_PATH/Contents/MacOS/CascadeDrop"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
fi

# Determine signing identity:
# - Explicit --sign / CODESIGN_IDENTITY (e.g. Developer ID Application in CI)
# - Or --auto-sign: pick a stable local certificate (Developer ID / Apple Development / CascadeDrop Local Signer)
#   so macOS TCC preserves Accessibility & Full Disk Access across future updates.
# - Otherwise ad-hoc "-" seal (works on any Mac with zero certificates).
if [[ -z "$SIGN_IDENTITY" && "$AUTO_SIGN" == true ]]; then
    DETECTED=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application|Apple Development|CascadeDrop Local Signer/ {print $2; exit}')
    if [[ -n "$DETECTED" ]]; then
        SIGN_IDENTITY="$DETECTED"
    fi
fi

if [[ -n "$SIGN_IDENTITY" ]]; then
    echo "Signing with stable identity: $SIGN_IDENTITY"
    codesign --force --deep --sign "$SIGN_IDENTITY" --identifier com.cascadedrop.app "$APP_PATH"
else
    codesign --force --deep --sign - --identifier com.cascadedrop.app "$APP_PATH"
fi
codesign --verify --deep --strict "$APP_PATH"

echo "Built: $APP_PATH"
if [[ "$SHOULD_RUN" == true ]]; then
    pkill -x CascadeDrop 2>/dev/null || true
    sleep 0.2
    echo "Launching $APP_PATH..."
    open -n "$APP_PATH"
fi
