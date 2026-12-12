#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="TinyASR Dictate"
EXEC_NAME="TinyASRDictate"
DIST_DIR="$SCRIPT_DIR/dist"
BUILD_TMP="$(mktemp -d)"
APP_DIR="$BUILD_TMP/$APP_NAME.app"
DMG_STAGE="$BUILD_TMP/dmg_stage"
OUTPUT_DMG="$DIST_DIR/TinyASR-Dictate-Native.dmg"

cleanup() {
    rm -rf "$BUILD_TMP"
}
trap cleanup EXIT

echo "========================================================"
echo "  ساخت TinyASR Dictate Pro v3.1 (Telegram TinyASR Native)"
echo "========================================================"

if ! command -v swiftc >/dev/null 2>&1; then
    echo "❌ کامپایلر swiftc پیدا نشد. ابتدا اجرا کنید: xcode-select --install"
    exit 1
fi

mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"
mkdir -p "$APP_DIR/Contents/Frameworks"
mkdir -p "$DMG_STAGE"
mkdir -p "$DIST_DIR"

echo "1/6) ساخت کتابخانه نیتیو Rust TinyASR (dkaraush/tinyasr)..."
bash "$SCRIPT_DIR/native/build_tinyasr_bridge.sh"

echo "2/6) کامپایل برنامه نیتیو SwiftUI + Cocoa..."
swiftc -O \
    -framework Cocoa \
    -framework SwiftUI \
    -framework Carbon \
    -framework AVFoundation \
    -framework ApplicationServices \
    -framework ServiceManagement \
    -framework UniformTypeIdentifiers \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    "$SCRIPT_DIR/src/Models.swift" \
    "$SCRIPT_DIR/src/HotkeyManager.swift" \
    "$SCRIPT_DIR/src/TextInjector.swift" \
    "$SCRIPT_DIR/src/AudioPipeline.swift" \
    "$SCRIPT_DIR/src/TinyASRFFI.swift" \
    "$SCRIPT_DIR/src/TinyASREngine.swift" \
    "$SCRIPT_DIR/src/ModelDownloader.swift" \
    "$SCRIPT_DIR/src/AppState.swift" \
    "$SCRIPT_DIR/src/FloatingHUD.swift" \
    "$SCRIPT_DIR/src/MainWindowView.swift" \
    "$SCRIPT_DIR/src/AppDelegate.swift" \
    "$SCRIPT_DIR/src/main.swift" \
    -o "$APP_DIR/Contents/MacOS/$EXEC_NAME"

echo "3/6) جاسازی کتابخانه نیتیو، منابع و مجوز GPL-3.0..."
cp "$SCRIPT_DIR/resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$SCRIPT_DIR/LICENSE" "$APP_DIR/Contents/Resources/LICENSE"
cp "$SCRIPT_DIR/native/out/libtinyasr_bridge.dylib" "$APP_DIR/Contents/Frameworks/libtinyasr_bridge.dylib"

echo "4/6) ساخت آیکون برنامه (AppIcon.icns)..."
ICONSET_DIR="$BUILD_TMP/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
if swift "$SCRIPT_DIR/resources/generate_icon.swift" "$ICONSET_DIR" 2>/dev/null && command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns" || true
fi

echo "5/6) امضای محلی (Ad-hoc Codesign)..."
codesign --force --sign - "$APP_DIR/Contents/Frameworks/libtinyasr_bridge.dylib"
codesign --force --deep --sign - "$APP_DIR"

echo "6/6) بسته‌بندی فایل نهایی DMG..."
cp -R "$APP_DIR" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

rm -f "$OUTPUT_DMG"
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$OUTPUT_DMG"

echo ""
echo "✅ فایل DMG آماده نصب با موتور نیتیو Telegram TinyASR ساخته شد:"
echo "   $OUTPUT_DMG"
echo ""
open "$OUTPUT_DMG"
