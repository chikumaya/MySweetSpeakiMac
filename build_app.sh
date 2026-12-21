#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

APP_NAME="MySweetSpeaki"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"
BUILD_DIR="$ROOT_DIR/.build-native"
MODULE_CACHE="/tmp/swift-module-cache"
TARGET_TRIPLE="$(uname -m)-apple-macosx13.0"

mkdir -p "$BUILD_DIR" "$MODULE_CACHE"

CORE_SOURCES=()
while IFS= read -r f; do
  CORE_SOURCES+=("$f")
done < <(find "$ROOT_DIR/Sources/Core" -name '*.swift' | sort)

APP_SOURCES=()
while IFS= read -r f; do
  APP_SOURCES+=("$f")
done < <(find "$ROOT_DIR/Sources/App" -name '*.swift' | sort)

echo "[1/3] Compiling SpeakiCore static object (-O)..."
swiftc \
  -target "$TARGET_TRIPLE" \
  -parse-as-library \
  -emit-module \
  -emit-object \
  -whole-module-optimization \
  -module-name SpeakiCore \
  -module-cache-path "$MODULE_CACHE" \
  -O \
  -emit-module-path "$BUILD_DIR/SpeakiCore.swiftmodule" \
  -o "$BUILD_DIR/SpeakiCore.o" \
  "${CORE_SOURCES[@]}"

echo "[2/3] Compiling & linking $APP_NAME executable (-O)..."
swiftc \
  -target "$TARGET_TRIPLE" \
  -parse-as-library \
  -whole-module-optimization \
  -module-cache-path "$MODULE_CACHE" \
  -O \
  -I "$BUILD_DIR" \
  -framework AppKit \
  -framework SwiftUI \
  -framework SpriteKit \
  -framework AVFoundation \
  -framework ImageIO \
  -framework CoreGraphics \
  "$BUILD_DIR/SpeakiCore.o" \
  "${APP_SOURCES[@]}" \
  -o "$BUILD_DIR/$APP_NAME"

echo "[3/3] Assembling $APP_NAME.app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/game_catalog.json" "$APP_BUNDLE/Contents/Resources/game_catalog.json"
rm -rf "$APP_BUNDLE/Contents/Resources/assets"
cp -R "$ROOT_DIR/Resources/assets" "$APP_BUNDLE/Contents/Resources/assets"

# Ad-hoc sign so macOS Gatekeeper / launchservices handles it cleanly locally
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE" || true
fi

echo "Built $APP_BUNDLE successfully."
