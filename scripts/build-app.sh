#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/FrameFit.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
VERSION="${VERSION:-1.4.0}"
BUILD_NUMBER="${BUILD_NUMBER:-6}"
UNIVERSAL="${UNIVERSAL:-1}"

ARCH_FLAGS=()
if [[ "$UNIVERSAL" == "1" ]]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
    echo "Building FrameFit v$VERSION (Universal: Apple Silicon + Intel)..."
else
    echo "Building FrameFit v$VERSION (native arch)..."
fi

if ! swift build -c release ${SWIFT_BUILD_FLAGS:-} "${ARCH_FLAGS[@]}" --package-path "$ROOT_DIR"; then
    if [[ "$UNIVERSAL" == "1" ]]; then
        echo "Universal build failed on this SDK; falling back to native architecture..."
        ARCH_FLAGS=()
        swift build -c release ${SWIFT_BUILD_FLAGS:-} --package-path "$ROOT_DIR"
    else
        exit 1
    fi
fi

BIN_DIR="$(swift build -c release ${SWIFT_BUILD_FLAGS:-} "${ARCH_FLAGS[@]}" --show-bin-path --package-path "$ROOT_DIR")"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_DIR/FrameFitApp" "$MACOS_DIR/FrameFit"
chmod +x "$MACOS_DIR/FrameFit"

cp "$BIN_DIR/framefit" "$DIST_DIR/framefit"
chmod +x "$DIST_DIR/framefit"

echo "Architectures:"
lipo -info "$MACOS_DIR/FrameFit" || true

# Generate multi-resolution macOS AppIcon.icns directly
swift "$ROOT_DIR/scripts/generate-icon.swift" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>FrameFit</string>
    <key>CFBundleExecutable</key>
    <string>FrameFit</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.framefit.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>FrameFit</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSPhotoLibraryUsageDescription</key>
    <string>FrameFit saves your resized, framed, and carousel-sliced photos into a FrameFit album in Apple Photos.</string>
    <key>NSPhotoLibraryAddUsageDescription</key>
    <string>FrameFit adds your exported photos and carousel slides to Apple Photos.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Folder</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.folder</string>
                <string>public.jpeg</string>
                <string>public.heic</string>
                <string>public.png</string>
                <string>public.tiff</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

# Ad-hoc code sign for clean local macOS execution
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

# Create distributable zip (app + CLI) and DMG installer
ZIP_PATH="$DIST_DIR/FrameFit-v$VERSION-macOS.zip"
rm -f "$ZIP_PATH"
(cd "$DIST_DIR" && ditto -c -k --sequesterRsrc --keepParent FrameFit.app "$ZIP_PATH")
(cd "$DIST_DIR" && zip -q "$ZIP_PATH" framefit)

DMG_STAGING="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/FrameFit-v$VERSION-macOS.dmg"
rm -rf "$DMG_STAGING" "$DMG_PATH"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
cp "$DIST_DIR/framefit" "$DMG_STAGING/framefit"
ln -s /Applications "$DMG_STAGING/Applications"
if hdiutil create -volname "FrameFit $VERSION" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH" >/dev/null 2>&1; then
    DMG_STATUS="$DMG_PATH"
else
    DMG_STATUS="(skipped in sandbox; run scripts/build-app.sh locally to build DMG)"
fi
rm -rf "$DMG_STAGING"

echo ""
echo "Build & packaging complete!"
echo "  macOS App : $APP_BUNDLE"
echo "  CLI Tool  : $DIST_DIR/framefit"
echo "  DMG       : $DMG_STATUS"
echo "  ZIP       : $ZIP_PATH"
echo ""
echo "Install:"
echo "  cp -R \"$APP_BUNDLE\" /Applications/"
echo "  cp \"$DIST_DIR/framefit\" /opt/homebrew/bin/framefit"
