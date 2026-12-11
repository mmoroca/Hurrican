#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

MACOS_MIN_VERSION="${MACOS_MIN_VERSION:-11.0}"
ARCHS="${MACOS_ARCHS:-arm64;x86_64}"
JOBS="$(sysctl -n hw.ncpu)"

APP="Hurrican.app"
BUILD_DIR="build-universal"
DEPS_INSTALL="$SCRIPT_DIR/build-macos-deps/install"

# 1. Asegurar dependencias estáticas universales (SDL2 + SDL2_image/ImageIO + SDL2_mixer/libxmp)
MACOS_MIN_VERSION="$MACOS_MIN_VERSION" MACOS_ARCHS="$ARCHS" "$SCRIPT_DIR/build_macos_deps.sh"

# 2. Compilar Hurrican universal (arm64 + x86_64) sin dependencias externas
echo "🔨 Compilando Hurrican (${ARCHS}, macOS ${MACOS_MIN_VERSION}+)..."
cmake -S "$SCRIPT_DIR" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DRENDERER=GL3 \
    -DMACOS_STATIC_DEPS=ON \
    -DCMAKE_PREFIX_PATH="$DEPS_INSTALL" \
    -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN_VERSION" \
    -DCMAKE_OSX_ARCHITECTURES="$ARCHS"
cmake --build "$BUILD_DIR" --parallel "$JOBS"

# 3. Construir estructura del .app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BUILD_DIR/hurrican" "$APP/Contents/MacOS/hurrican"
chmod +x "$APP/Contents/MacOS/hurrican"

# Copiar data/ y lang/ excluyendo herramientas de Linux/basura de macOS
rsync -a \
    --exclude='.DS_Store' \
    --exclude='clipboard' \
    --exclude='textures/pvr' \
    data "$APP/Contents/Resources/"
rsync -a \
    --exclude='.DS_Store' \
    lang "$APP/Contents/Resources/"

# 4. Compilar launcher universal (Objective-C / AppKit, macOS 11.0+)
echo "🔨 Compilando launcher universal (${ARCHS}, macOS ${MACOS_MIN_VERSION}+)..."
ARCH_FLAGS=()
IFS=';' read -ra ARCH_ARRAY <<< "$ARCHS"
for a in "${ARCH_ARRAY[@]}"; do
    ARCH_FLAGS+=(-arch "$a")
done

clang "${ARCH_FLAGS[@]}" \
    -mmacosx-version-min="$MACOS_MIN_VERSION" \
    -fobjc-arc -O2 -Wall -Wextra \
    -framework Cocoa \
    launcher/main.m \
    -o "$APP/Contents/MacOS/hurrican-launcher"
chmod +x "$APP/Contents/MacOS/hurrican-launcher"

# 5. Icono
ICONSET=$(mktemp -d)/icon.iconset
mkdir -p "$ICONSET"
SRC="data/images/hurrican-logo.png"
sips -z 16 16     "$SRC" --out "$ICONSET/icon_16x16.png"      >/dev/null 2>&1
sips -z 32 32     "$SRC" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null 2>&1
sips -z 32 32     "$SRC" --out "$ICONSET/icon_32x32.png"      >/dev/null 2>&1
sips -z 64 64     "$SRC" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null 2>&1
sips -z 128 128   "$SRC" --out "$ICONSET/icon_128x128.png"    >/dev/null 2>&1
sips -z 256 256   "$SRC" --out "$ICONSET/icon_128x128@2x.png" >/dev/null 2>&1
sips -z 256 256   "$SRC" --out "$ICONSET/icon_256x256.png"    >/dev/null 2>&1
sips -z 512 512   "$SRC" --out "$ICONSET/icon_256x256@2x.png" >/dev/null 2>&1
sips -z 512 512   "$SRC" --out "$ICONSET/icon_512x512.png"    >/dev/null 2>&1
sips -z 1024 1024 "$SRC" --out "$ICONSET/icon_512x512@2x.png" >/dev/null 2>&1
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/icon.icns"
rm -rf "${ICONSET%/*}"

# 6. Info.plist
cat > "$APP/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>hurrican-launcher</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.hurricangame.hurrican</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Hurrican</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleIconFile</key>
    <string>icon</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MACOS_MIN_VERSION}</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# 7. Limpiar atributos extendidos y firma ad-hoc
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"

# 8. Verificación estricta de compatibilidad y dependencias
echo "🔍 Verificando binarios, minos (${MACOS_MIN_VERSION}) y dependencias..."
for bin in "$APP/Contents/MacOS/hurrican" "$APP/Contents/MacOS/hurrican-launcher"; do
    echo "   • $(basename "$bin"): $(lipo -archs "$bin")"
    for a in "${ARCH_ARRAY[@]}"; do
        if ! lipo -archs "$bin" | grep -qw "$a"; then
            echo "❌ Falta arquitectura $a en $bin"
            exit 1
        fi
        non_sys=$(otool -arch "$a" -L "$bin" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/|/usr/lib/)' || true)
        if [ -n "$non_sys" ]; then
            echo "❌ Dependencias externas detectadas en $bin ($a):"
            echo "$non_sys"
            exit 1
        fi
    done
    bad_minos=$(vtool -show-build "$bin" | awk -v expected="$MACOS_MIN_VERSION" '/minos/ && $2 != expected {print $2}' || true)
    if [ -n "$bad_minos" ]; then
        echo "❌ minos inesperado en $bin: $bad_minos (esperado $MACOS_MIN_VERSION)"
        exit 1
    fi
done
codesign --verify --deep --strict "$APP"
echo "✅ Verificación Mach-O y firma superada (0 dependencias externas, minos ${MACOS_MIN_VERSION})"

# 9. Crear DMG
VOL=$(mktemp -d)
ditto "$APP" "$VOL/Hurrican.app"
ln -s /Applications "$VOL/Applications"

cat > "$VOL/README.txt" << 'EOF'
Hurrican for macOS (Universal: Apple Silicon & Intel, macOS 11.0+)
==================================================================

This application is distributed "AS IS", without warranty of any kind,
either express or implied. The author shall not be liable for any
damage, data loss, or issue that may occur on your machine.

Usage:
  1. Drag Hurrican.app to the Applications folder
  2. First launch (unsigned/ad-hoc build):
     Right-click Hurrican.app -> Open -> Open
     (On macOS Sequoia/Tahoe+, if blocked: System Settings -> Privacy & Security -> Open Anyway)
  3. Enjoy!

Logs are saved to: ~/Library/Logs/Hurrican/
Config & saves:    ~/.config/hurrican/ and ~/.local/share/hurrican/

Original game: https://www.winterworks.de
Fork: https://github.com/HurricanGame/Hurrican
macOS port: @mmoroca 2026
EOF

hdiutil create -volname "Hurrican" -srcfolder "$VOL" -ov -format UDZO Hurrican.dmg
rm -rf "${VOL:?}"

echo "✅ Listo: Hurrican.dmg ($(du -h Hurrican.dmg | awk '{print $1}'))"
