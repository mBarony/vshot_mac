#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/build/VShot.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

echo "Compilando VShot (release, otimizado)..."
CLANG_CACHE="${CLANG_MODULE_CACHE_PATH:-/tmp/vshot-clang-cache}"
CLANG_MODULE_CACHE_PATH="$CLANG_CACHE" \
SWIFT_DRIVER_CLANG_MODULE_CACHE_PATH="$CLANG_CACHE" \
swift build \
    --package-path "$ROOT" \
    -c release \
    --cache-path /tmp/vshot-spm-cache \
    --config-path /tmp/vshot-spm-config \
    --security-path /tmp/vshot-spm-sec \
    --disable-sandbox \
    -Xswiftc -module-cache-path -Xswiftc "$CLANG_CACHE" \
    -Xbuild-tools-swiftc -module-cache-path -Xbuild-tools-swiftc "$CLANG_CACHE" \
    -Xswiftc -file-prefix-map -Xswiftc "$ROOT=." \
    -Xswiftc -debug-prefix-map -Xswiftc "$ROOT=." \
    -Xswiftc -O

BIN_PATH="$(find "$ROOT/.build" -path "*Release*/VShot" -o -path "*/release/VShot" | grep -v '\.dSYM' | head -n 1)"
if [[ -z "$BIN_PATH" || ! -f "$BIN_PATH" ]]; then
    echo "Erro: binário release VShot não encontrado em .build/" >&2
    exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR/icons"

cp "$BIN_PATH" "$MACOS_DIR/VShot"
strip -x "$MACOS_DIR/VShot" 2>/dev/null || true
cp "$ROOT/AppBundle/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/AppBundle/AppIcon.icns" "$RES_DIR/AppIcon.icns"
cp "$ROOT/Sources/VShotCore/Resources/icons/"*.svg "$RES_DIR/icons/"

# Also copy SwiftPM resource bundle if present
RES_BUNDLE="$(find "$ROOT/.build" -name "VShot_VShotCore.bundle" -type d | grep -i release | head -n 1 || true)"
if [[ -n "$RES_BUNDLE" && -d "$RES_BUNDLE" ]]; then
    cp -R "$RES_BUNDLE" "$RES_DIR/"
fi

codesign --force --deep --sign - "$APP_DIR" 2>/dev/null || true

BIN_SIZE="$(du -h "$MACOS_DIR/VShot" | awk '{print $1}')"
APP_SIZE="$(du -sh "$APP_DIR" | awk '{print $1}')"
echo "Pronto: $APP_DIR (binário: $BIN_SIZE, bundle total: $APP_SIZE)"
