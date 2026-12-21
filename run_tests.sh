#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

BUILD_DIR="$ROOT_DIR/.build-native"
MODULE_CACHE="/tmp/swift-module-cache"
TARGET_TRIPLE="$(uname -m)-apple-macosx13.0"
mkdir -p "$BUILD_DIR" "$MODULE_CACHE"

CORE_SOURCES=()
while IFS= read -r f; do
  CORE_SOURCES+=("$f")
done < <(find "$ROOT_DIR/Sources/Core" -name '*.swift' | sort)

echo "[1/3] Compiling SpeakiCore module..."
swiftc \
  -target "$TARGET_TRIPLE" \
  -parse-as-library \
  -emit-module \
  -emit-object \
  -whole-module-optimization \
  -module-name SpeakiCore \
  -module-cache-path "$MODULE_CACHE" \
  -O \
  -I "$BUILD_DIR" \
  -emit-module-path "$BUILD_DIR/SpeakiCore.swiftmodule" \
  -o "$BUILD_DIR/SpeakiCore.o" \
  "${CORE_SOURCES[@]}"

echo "[2/3] Compiling VerifyNativeGame test runner..."
swiftc \
  -target "$TARGET_TRIPLE" \
  -module-cache-path "$MODULE_CACHE" \
  -I "$BUILD_DIR" \
  -framework Foundation \
  -framework AVFoundation \
  "$BUILD_DIR/SpeakiCore.o" \
  "$ROOT_DIR/Tests/VerifyNativeGame.swift" \
  -o "$BUILD_DIR/VerifyNativeGame"

echo "[3/3] Running headless SpeakiCore verification tests..."
"$BUILD_DIR/VerifyNativeGame"
