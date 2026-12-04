#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="RMetronome"
EXECUTABLE_NAME="RMetronome"
PRODUCT_NAME="r-metronome-app"
BUNDLE_ID="com.randan.r-metronome"
RESOURCE_BUNDLE_NAME="r-metronome_RMetronomeApp.bundle"
ASSET_CATALOG="$ROOT_DIR/Sources/RMetronomeApp/Resources/Assets.xcassets"
ICON_COMPOSER_FILE="$ROOT_DIR/Sources/RMetronomeApp/Resources/AppIcon.icon"
PARTIAL_INFO_PLIST="$ROOT_DIR/.build/asset-info.plist"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
DMG_PATH="$DIST_DIR/$APP_NAME.dmg"
DMG_ROOT_DIR="$DIST_DIR/dmg-root"
TMP_DMG_PATH="$DIST_DIR/$APP_NAME.tmp.dmg"
DMG_BACKGROUND_DIR="$DMG_ROOT_DIR/.background"
DMG_BACKGROUND_PPM="$DMG_BACKGROUND_DIR/background.ppm"
DMG_BACKGROUND_PNG="$DMG_BACKGROUND_DIR/background.png"

cd "$ROOT_DIR"

export XDG_CACHE_HOME="$ROOT_DIR/.build/cache"
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-module-cache"
mkdir -p "$XDG_CACHE_HOME" "$CLANG_MODULE_CACHE_PATH"

BUILD_NUMBER="${RMETRONOME_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
MARKETING_VERSION="${RMETRONOME_VERSION:-0.1.$BUILD_NUMBER}"

BINARY_DIR="$(swift build -c release --show-bin-path)"
swift build -c release --product "$PRODUCT_NAME"

BINARY_PATH="$BINARY_DIR/$PRODUCT_NAME"

if [[ -z "${BINARY_PATH:-}" || ! -x "$BINARY_PATH" ]]; then
    echo "Release binary not found for $PRODUCT_NAME" >&2
    exit 1
fi

rm -rf "$APP_DIR" "$DMG_PATH" "$TMP_DMG_PATH" "$DMG_ROOT_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "$MACOS_DIR/$EXECUTABLE_NAME"
chmod 755 "$MACOS_DIR/$EXECUTABLE_NAME"
if [[ -d "$BINARY_DIR/$RESOURCE_BUNDLE_NAME" ]]; then
    cp -R "$BINARY_DIR/$RESOURCE_BUNDLE_NAME" "$RESOURCES_DIR/$RESOURCE_BUNDLE_NAME"
else
    echo "warning: $RESOURCE_BUNDLE_NAME not found next to release binary; localized resources may be unavailable." >&2
fi

compile_asset_catalog() {
    xcrun actool "$ASSET_CATALOG" \
        --compile "$RESOURCES_DIR" \
        --platform macosx \
        --target-device mac \
        --minimum-deployment-target 14.0 \
        --app-icon AppIcon \
        --output-partial-info-plist "$PARTIAL_INFO_PLIST"
}

compile_icon_composer_file() {
    xcrun actool "$ICON_COMPOSER_FILE" \
        --compile "$RESOURCES_DIR" \
        --platform macosx \
        --target-device mac \
        --minimum-deployment-target 14.0 \
        --app-icon AppIcon \
        --include-all-app-icons \
        --output-partial-info-plist "$PARTIAL_INFO_PLIST"
}

if [[ -e "$ICON_COMPOSER_FILE" ]]; then
    if ! compile_icon_composer_file; then
        echo "error: failed to compile $ICON_COMPOSER_FILE." >&2
        echo "Open and re-save the Icon Composer file, then run make dmg again." >&2
        exit 1
    fi
else
    echo "warning: $ICON_COMPOSER_FILE not found; building static PNG app icon fallback only." >&2
    compile_asset_catalog
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>uk</string>
        <string>fr</string>
    </array>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$MARKETING_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
PLIST

mkdir -p "$DMG_ROOT_DIR"
cp -R "$APP_DIR" "$DMG_ROOT_DIR/$APP_NAME.app"
ln -s /Applications "$DMG_ROOT_DIR/Applications"

mkdir -p "$DMG_BACKGROUND_DIR"
python3 - "$DMG_BACKGROUND_PPM" <<'PY'
import sys

path = sys.argv[1]
width, height = 640, 360
background = (31, 31, 31)
arrow = (186, 186, 186)
pixels = [background] * (width * height)

def set_pixel(x, y, color):
    if 0 <= x < width and 0 <= y < height:
        pixels[y * width + x] = color

def line(x0, y0, x1, y1, color):
    dx = abs(x1 - x0)
    dy = -abs(y1 - y0)
    sx = 1 if x0 < x1 else -1
    sy = 1 if y0 < y1 else -1
    err = dx + dy
    while True:
        for ox in range(-2, 3):
            for oy in range(-2, 3):
                set_pixel(x0 + ox, y0 + oy, color)
        if x0 == x1 and y0 == y1:
            break
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x0 += sx
        if e2 <= dx:
            err += dx
            y0 += sy

line(268, 180, 372, 180, arrow)
line(372, 180, 338, 146, arrow)
line(372, 180, 338, 214, arrow)

with open(path, "w", encoding="ascii") as file:
    file.write(f"P3\n{width} {height}\n255\n")
    for index, (red, green, blue) in enumerate(pixels):
        file.write(f"{red} {green} {blue} ")
        if index % 8 == 7:
            file.write("\n")
PY
sips -s format png "$DMG_BACKGROUND_PPM" --out "$DMG_BACKGROUND_PNG" >/dev/null
rm -f "$DMG_BACKGROUND_PPM"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$DMG_ROOT_DIR" \
    -ov \
    -format UDRW \
    "$TMP_DMG_PATH" >/dev/null

ATTACH_OUTPUT=""
MOUNT_DIR=""
DEVICE=""
detach_device() {
    local device="$1"
    local attempt

    for attempt in 1 2 3 4 5; do
        if hdiutil detach "$device" -force -quiet; then
            sleep 1
            return 0
        fi
        sleep 1
    done

    return 1
}
cleanup() {
    if [[ -n "$DEVICE" ]]; then
        detach_device "$DEVICE" || true
    fi
    rm -f "$TMP_DMG_PATH" || true
}
trap cleanup EXIT

ATTACH_OUTPUT="$(hdiutil attach "$TMP_DMG_PATH" -nobrowse -noverify -noautoopen)"
DEVICE="$(awk '$NF ~ /^\// {print $1; exit}' <<<"$ATTACH_OUTPUT")"
MOUNT_DIR="$(awk '$NF ~ /^\// {print $NF; exit}' <<<"$ATTACH_OUTPUT")"

if [[ -z "$DEVICE" || -z "$MOUNT_DIR" ]]; then
    echo "error: failed to mount temporary DMG." >&2
    exit 1
fi

osascript <<APPLESCRIPT
set mountedVolume to POSIX file "$MOUNT_DIR" as alias
set backgroundImage to POSIX file "$MOUNT_DIR/.background/background.png" as alias

tell application "Finder"
    open mountedVolume
    set current view of container window of mountedVolume to icon view
    set toolbar visible of container window of mountedVolume to false
    set statusbar visible of container window of mountedVolume to false
    set bounds of container window of mountedVolume to {220, 140, 860, 500}
    set theViewOptions to icon view options of container window of mountedVolume
    set arrangement of theViewOptions to not arranged
    set icon size of theViewOptions to 96
    set background picture of theViewOptions to backgroundImage
    set position of item "$APP_NAME.app" of mountedVolume to {170, 180}
    set position of item "Applications" of mountedVolume to {470, 180}
    close container window of mountedVolume
    open mountedVolume
    update mountedVolume without registering applications
    delay 1
    close container window of mountedVolume
end tell
APPLESCRIPT

sync
detach_device "$DEVICE"
DEVICE=""

hdiutil convert "$TMP_DMG_PATH" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$DMG_PATH" \
    -ov >/dev/null

echo "$DMG_PATH"
