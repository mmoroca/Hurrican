#!/bin/bash
# Builds universal (arm64 + x86_64) static macOS 11.0+ dependencies for Hurrican:
#   - SDL2 2.32.10
#   - libxmp 4.7.4
#   - SDL2_image 2.8.12 (macOS ImageIO backend: PNG/JPG/BMP/GIF/TIFF, zero external deps)
#   - SDL2_mixer 2.8.2  (WAV + libxmp .it/.mod/.xm/.s3m + built-in dr_flac/minimp3/stb_vorbis)
#
# Output prefix: ./build-macos-deps/install

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEPS_ROOT="$SCRIPT_DIR/build-macos-deps"
DOWNLOADS="$DEPS_ROOT/downloads"
SRC="$DEPS_ROOT/src"
BUILD="$DEPS_ROOT/build"
INSTALL="$DEPS_ROOT/install"

MACOS_MIN_VERSION="${MACOS_MIN_VERSION:-11.0}"
ARCHS="${MACOS_ARCHS:-arm64;x86_64}"
JOBS="$(sysctl -n hw.ncpu)"

SDL2_VER="2.32.10"
LIBXMP_VER="4.7.4"
SDL2_IMAGE_VER="2.8.12"
SDL2_MIXER_VER="2.8.2"

STAMP="$INSTALL/.deps-${SDL2_VER}-${LIBXMP_VER}-${SDL2_IMAGE_VER}-${SDL2_MIXER_VER}-${MACOS_MIN_VERSION}-${ARCHS//;/_}"

if [ -f "$STAMP" ] && [ "${1:-}" != "--force" ]; then
    echo "✅ Universal macOS dependencies already built in $INSTALL"
    echo "   (pass --force to rebuild)"
    exit 0
fi

mkdir -p "$DOWNLOADS" "$SRC" "$BUILD" "$INSTALL"

download_and_extract() {
    local url="$1"
    local archive="$2"
    local dirname="$3"

    if [ ! -f "$DOWNLOADS/$archive" ]; then
        echo "⬇️  Downloading $archive..."
        curl -fsSL -o "$DOWNLOADS/$archive" "$url"
    fi
    if [ ! -d "$SRC/$dirname" ]; then
        echo "📦 Extracting $archive..."
        tar -xzf "$DOWNLOADS/$archive" -C "$SRC"
    fi
}

download_and_extract \
    "https://github.com/libsdl-org/SDL/releases/download/release-${SDL2_VER}/SDL2-${SDL2_VER}.tar.gz" \
    "SDL2-${SDL2_VER}.tar.gz" \
    "SDL2-${SDL2_VER}"

download_and_extract \
    "https://github.com/libxmp/libxmp/releases/download/libxmp-${LIBXMP_VER}/libxmp-${LIBXMP_VER}.tar.gz" \
    "libxmp-${LIBXMP_VER}.tar.gz" \
    "libxmp-${LIBXMP_VER}"

download_and_extract \
    "https://github.com/libsdl-org/SDL_image/releases/download/release-${SDL2_IMAGE_VER}/SDL2_image-${SDL2_IMAGE_VER}.tar.gz" \
    "SDL2_image-${SDL2_IMAGE_VER}.tar.gz" \
    "SDL2_image-${SDL2_IMAGE_VER}"

download_and_extract \
    "https://github.com/libsdl-org/SDL_mixer/releases/download/release-${SDL2_MIXER_VER}/SDL2_mixer-${SDL2_MIXER_VER}.tar.gz" \
    "SDL2_mixer-${SDL2_MIXER_VER}.tar.gz" \
    "SDL2_mixer-${SDL2_MIXER_VER}"

# Prevent pkg-config from picking up Homebrew libraries
unset PKG_CONFIG_PATH || true
export PKG_CONFIG_LIBDIR=""

COMMON_CMAKE_ARGS=(
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_INSTALL_PREFIX="$INSTALL"
    -DCMAKE_PREFIX_PATH="$INSTALL"
    -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local"
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN_VERSION"
    -DCMAKE_OSX_ARCHITECTURES="$ARCHS"
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON
)

echo "🔨 Building SDL2 ${SDL2_VER} (${ARCHS}, macOS ${MACOS_MIN_VERSION}+)..."
rm -rf "$BUILD/SDL2"
cmake -S "$SRC/SDL2-${SDL2_VER}" -B "$BUILD/SDL2" \
    "${COMMON_CMAKE_ARGS[@]}" \
    -DSDL_SHARED=OFF \
    -DSDL_STATIC=ON \
    -DSDL_TEST=OFF
cmake --build "$BUILD/SDL2" --parallel "$JOBS"
cmake --install "$BUILD/SDL2"

echo "🔨 Building libxmp ${LIBXMP_VER} (${ARCHS}, macOS ${MACOS_MIN_VERSION}+)..."
rm -rf "$BUILD/libxmp"
cmake -S "$SRC/libxmp-${LIBXMP_VER}" -B "$BUILD/libxmp" \
    "${COMMON_CMAKE_ARGS[@]}" \
    -DBUILD_STATIC=ON \
    -DBUILD_SHARED=OFF \
    -DWITH_UNIT_TESTS=OFF
cmake --build "$BUILD/libxmp" --parallel "$JOBS"
cmake --install "$BUILD/libxmp"

echo "🔨 Building SDL2_image ${SDL2_IMAGE_VER} (ImageIO backend, ${ARCHS}, macOS ${MACOS_MIN_VERSION}+)..."
rm -rf "$BUILD/SDL2_image"
cmake -S "$SRC/SDL2_image-${SDL2_IMAGE_VER}" -B "$BUILD/SDL2_image" \
    "${COMMON_CMAKE_ARGS[@]}" \
    -DBUILD_SHARED_LIBS=OFF \
    -DSDL2IMAGE_DEPS_SHARED=OFF \
    -DSDL2IMAGE_VENDORED=OFF \
    -DSDL2IMAGE_SAMPLES=OFF \
    -DSDL2IMAGE_TESTS=OFF \
    -DSDL2IMAGE_BACKEND_IMAGEIO=ON \
    -DSDL2IMAGE_BACKEND_STB=OFF \
    -DSDL2IMAGE_AVIF=OFF \
    -DSDL2IMAGE_JXL=OFF \
    -DSDL2IMAGE_WEBP=OFF \
    -DSDL2IMAGE_TIF=OFF \
    -DSDL2IMAGE_PNG=ON \
    -DSDL2IMAGE_JPG=ON \
    -DSDL2IMAGE_BMP=ON
cmake --build "$BUILD/SDL2_image" --parallel "$JOBS"
cmake --install "$BUILD/SDL2_image"

# Work around SDL2_image 2.8.x bug: SDL2_imageConfig.cmake calls find_dependency(JPEG/PNG)
# even when using the native macOS ImageIO backend (which needs neither libjpeg nor libpng).
python3 - "$INSTALL/lib/cmake/SDL2_image/SDL2_imageConfig.cmake" <<'PY'
import sys
p = sys.argv[1]
txt = open(p, "r").read()
txt = txt.replace(
    "if(SDL2IMAGE_JPG AND NOT SDL2IMAGE_VENDORED AND NOT TARGET JPEG::JPEG)",
    "if(SDL2IMAGE_JPG AND NOT SDL2IMAGE_VENDORED AND NOT SDL2IMAGE_BACKEND_IMAGEIO AND NOT SDL2IMAGE_BACKEND_STB AND NOT TARGET JPEG::JPEG)",
)
txt = txt.replace(
    "if(SDL2IMAGE_PNG AND NOT SDL2IMAGE_VENDORED AND NOT TARGET PNG::PNG)",
    "if(SDL2IMAGE_PNG AND NOT SDL2IMAGE_VENDORED AND NOT SDL2IMAGE_BACKEND_IMAGEIO AND NOT SDL2IMAGE_BACKEND_STB AND NOT TARGET PNG::PNG)",
)
open(p, "w").write(txt)
PY

echo "🔨 Building SDL2_mixer ${SDL2_MIXER_VER} (WAV + libxmp, ${ARCHS}, macOS ${MACOS_MIN_VERSION}+)..."
rm -rf "$BUILD/SDL2_mixer"
cmake -S "$SRC/SDL2_mixer-${SDL2_MIXER_VER}" -B "$BUILD/SDL2_mixer" \
    "${COMMON_CMAKE_ARGS[@]}" \
    -DBUILD_SHARED_LIBS=OFF \
    -DSDL2MIXER_DEPS_SHARED=OFF \
    -DSDL2MIXER_VENDORED=OFF \
    -DSDL2MIXER_SAMPLES=OFF \
    -DSDL2MIXER_CMD=OFF \
    -DSDL2MIXER_WAVE=ON \
    -DSDL2MIXER_MOD=ON \
    -DSDL2MIXER_MOD_XMP=ON \
    -DSDL2MIXER_MOD_XMP_SHARED=OFF \
    -DSDL2MIXER_MOD_MODPLUG=OFF \
    -DSDL2MIXER_FLAC=ON \
    -DSDL2MIXER_FLAC_LIBFLAC=OFF \
    -DSDL2MIXER_FLAC_DRFLAC=ON \
    -DSDL2MIXER_MP3=ON \
    -DSDL2MIXER_MP3_MINIMP3=ON \
    -DSDL2MIXER_MP3_MPG123=OFF \
    -DSDL2MIXER_VORBIS=STB \
    -DSDL2MIXER_OPUS=OFF \
    -DSDL2MIXER_GME=OFF \
    -DSDL2MIXER_MIDI=OFF \
    -DSDL2MIXER_WAVPACK=OFF
cmake --build "$BUILD/SDL2_mixer" --parallel "$JOBS"
cmake --install "$BUILD/SDL2_mixer"

echo "🔍 Verifying static libraries..."
for lib in "$INSTALL"/lib/libSDL2.a "$INSTALL"/lib/libSDL2_image.a "$INSTALL"/lib/libSDL2_mixer.a "$INSTALL"/lib/libxmp.a; do
    echo "   $(basename "$lib"): $(lipo -archs "$lib")"
done

rm -f "$INSTALL"/.deps-*
touch "$STAMP"
echo "✅ Universal macOS static dependencies ready in $INSTALL"
