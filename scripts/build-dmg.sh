#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="1.0.0"
UNIVERSAL=false
OUTPUT_DIR="$ROOT_DIR/dist"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            VERSION="${2#v}"
            shift 2
            ;;
        --universal)
            UNIVERSAL=true
            shift
            ;;
        --output-dir)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cascadedrop-dmg.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT

BUILD_APP_ARGS=(--release --output-dir "$STAGING_DIR")
if [[ "$UNIVERSAL" == true ]]; then
    BUILD_APP_ARGS+=(--universal)
fi

"$ROOT_DIR/scripts/build-app.sh" "${BUILD_APP_ARGS[@]}"

# Patch CFBundleShortVersionString in staged Info.plist to match release version
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$STAGING_DIR/CascadeDrop.app/Contents/Info.plist"
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    codesign --force --deep --sign "$CODESIGN_IDENTITY" --options runtime --identifier com.cascadedrop.app "$STAGING_DIR/CascadeDrop.app"
else
    codesign --force --deep --sign - --identifier com.cascadedrop.app "$STAGING_DIR/CascadeDrop.app"
fi
codesign --verify --deep --strict "$STAGING_DIR/CascadeDrop.app"

# Add Applications symlink for drag-and-drop install
ln -s /Applications "$STAGING_DIR/Applications"

mkdir -p "$OUTPUT_DIR"
DMG_NAME="CascadeDrop-${VERSION}.dmg"
DMG_PATH="$OUTPUT_DIR/$DMG_NAME"
rm -f "$DMG_PATH" "$DMG_PATH.sha256"

echo "Creating DMG: $DMG_PATH"
hdiutil create \
    -volname "CascadeDrop" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

(cd "$OUTPUT_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")

echo "Created:"
ls -lh "$DMG_PATH" "$DMG_PATH.sha256"
cat "$DMG_PATH.sha256"
