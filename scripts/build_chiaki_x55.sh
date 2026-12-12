#!/bin/bash
# Cross-build the SDL2 Chiaki client for the installed ROCKNIX ABI.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/chiaki-rocknix"
W="$ROOT/work"
DEPS="$W/deps"
S="$W/src"
B="$W/build"
SYS="$W/sysroot"
OUT="$ROOT/out"
HOST="${X55_SSH_HOST:-${1:-}}"
JOBS="${JOBS:-4}"
ZIG="$W/toolchain/zig"
CM="$W/toolchain/cmake/CMake.app/Contents/bin/cmake"
CC="$W/toolchain/zig-aarch64-linux-cc"

for cmd in curl tar shasum ssh xcrun python3 git; do command -v "$cmd" >/dev/null || { echo "Missing $cmd" >&2; exit 1; }; done
[ -n "$HOST" ] || { echo "Usage: $0 <X55-IP> (or set X55_SSH_HOST)" >&2; exit 2; }
mkdir -p "$DEPS" "$S" "$B" "$OUT" "$W/toolchain"

fetch() {
  local name="$1" url="$2" sum="$3"
  [ -f "$DEPS/$name" ] || curl -fL --retry 3 "$url" -o "$DEPS/$name"
  [ "$(shasum -a 256 "$DEPS/$name" | awk '{print $1}')" = "$sum" ] || { echo "Bad SHA256: $name" >&2; exit 1; }
}
fetch ffmpeg.tar.xz https://ffmpeg.org/releases/ffmpeg-9.0.tar.xz 7f607a00dd0d28a729d5a4811205812eef01cf6ef6155025febb6f36a9062d52
fetch SDL2.tar.gz https://www.libsdl.org/release/SDL2-2.32.10.tar.gz 5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
fetch openssl.tar.gz https://github.com/openssl/openssl/releases/download/openssl-3.6.3/openssl-3.6.3.tar.gz 243a86649cf6f23eeb6a2ff2456e09e5d77dd9018a54d3d96b0c6bdd6ba6c7f1
fetch opus.tar.gz https://ftp.osuosl.org/pub/xiph/releases/opus/opus-1.6.1.tar.gz 6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1

if [ ! -x "$ZIG/zig" ]; then
  mkdir -p "$ZIG"
  curl -fL https://ziglang.org/download/0.17.1/zig-aarch64-macos-0.17.1.tar.xz -o "$W/toolchain/zig.tar.xz"
  echo '75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d  '"$W/toolchain/zig.tar.xz" | shasum -a 256 -c -
  tar -xJf "$W/toolchain/zig.tar.xz" -C "$ZIG" --strip-components=1
fi
if [ ! -x "$CM" ]; then
  mkdir -p "$W/toolchain/cmake"
  curl -fL https://github.com/Kitware/CMake/releases/download/v4.5.1/cmake-4.5.1-macos-universal.tar.gz -o "$W/toolchain/cmake.tar.gz"
  echo 'e1fb288543e4eb2a410e385ecebc64323bda51f0205782f2b094ccd5d572ca2d  '"$W/toolchain/cmake.tar.gz" | shasum -a 256 -c -
  tar -xzf "$W/toolchain/cmake.tar.gz" -C "$W/toolchain/cmake" --strip-components=1
fi
PROTOC_DIR="$W/toolchain/protoc"
if [ ! -x "$PROTOC_DIR/bin/protoc" ]; then
  mkdir -p "$PROTOC_DIR"
  curl -fL https://github.com/protocolbuffers/protobuf/releases/download/v29.3/protoc-29.3-osx-aarch_64.zip -o "$W/toolchain/protoc.zip"
  echo '2b8a3403cd097f95f3ba656e14b76c732b6b26d7f183330b11e36ef2bc028765  '"$W/toolchain/protoc.zip" | shasum -a 256 -c -
  ditto -x -k "$W/toolchain/protoc.zip" "$PROTOC_DIR"
fi
export PATH="$PROTOC_DIR/bin:$PATH"
PYTHON_DEPS="$W/toolchain/python"
if [ ! -d "$PYTHON_DEPS/google/protobuf" ]; then
  python3 -m pip install --disable-pip-version-check --target "$PYTHON_DEPS" 'protobuf==5.29.3'
fi
export PYTHONPATH="$PYTHON_DEPS${PYTHONPATH:+:$PYTHONPATH}"
if [ -f "$ROOT/.gitmodules" ]; then
  git -C "$ROOT" submodule update --init --recursive chiaki-rocknix
fi
PATCH_FILE="$ROOT/patches/ffmpeg9-compat.patch"
SETTINGS_PATCH="$ROOT/patches/l3r3-settings-menu.patch"
for patch_file in "$PATCH_FILE" "$SETTINGS_PATCH"; do
  [ -f "$patch_file" ] || continue
  if git -C "$SRC" apply --reverse --check "$patch_file" >/dev/null 2>&1; then
    : # patch is already applied in a working checkout
  elif git -C "$SRC" apply --check "$patch_file" >/dev/null 2>&1; then
    git -C "$SRC" apply "$patch_file"
  else
    echo "Cannot apply patch $patch_file to $SRC" >&2; exit 1
  fi
done
if [ ! -f "$SRC/third-party/nanopb/generator/nanopb_generator.py" ]; then
  echo "Missing Chiaki source/submodules at $SRC" >&2; exit 1
fi

for spec in 'ffmpeg.tar.xz ffmpeg x' 'SDL2.tar.gz SDL2 z' 'openssl.tar.gz openssl z' 'opus.tar.gz opus z'; do
  read -r archive dir mode <<< "$spec"
  if [ ! -f "$S/$dir/.unpacked" ]; then
    rm -rf "$S/$dir"; mkdir -p "$S/$dir"
    if [ "$mode" = x ]; then tar -xf "$DEPS/$archive" -C "$S/$dir" --strip-components=1
    else tar -xzf "$DEPS/$archive" -C "$S/$dir" --strip-components=1; fi
    touch "$S/$dir/.unpacked"
  fi
done

export ZIG_GLOBAL_CACHE_DIR="$W/cache/zig-global" ZIG_LOCAL_CACHE_DIR="$W/cache/zig-local"
mkdir -p "$ZIG_GLOBAL_CACHE_DIR" "$ZIG_LOCAL_CACHE_DIR"
cat > "$W/toolchain/zig-aarch64-linux-cc" <<'SH'
#!/bin/sh
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
export ZIG_GLOBAL_CACHE_DIR="$ROOT/work/cache/zig-global" ZIG_LOCAL_CACHE_DIR="$ROOT/work/cache/zig-local"
exec "$HERE/zig/zig" cc -target aarch64-linux-gnu.2.44 "$@"
SH
cat > "$W/toolchain/zig-aarch64-linux-ar" <<'SH'
#!/bin/sh
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
export ZIG_GLOBAL_CACHE_DIR="$ROOT/work/cache/zig-global" ZIG_LOCAL_CACHE_DIR="$ROOT/work/cache/zig-local"
exec "$HERE/zig/zig" ar "$@"
SH
cat > "$W/toolchain/zig-aarch64-linux-ranlib" <<'SH'
#!/bin/sh
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
export ZIG_GLOBAL_CACHE_DIR="$ROOT/work/cache/zig-global" ZIG_LOCAL_CACHE_DIR="$ROOT/work/cache/zig-local"
exec "$HERE/zig/zig" ranlib "$@"
SH
chmod +x "$W/toolchain/zig-aarch64-linux-cc" "$W/toolchain/zig-aarch64-linux-ar" "$W/toolchain/zig-aarch64-linux-ranlib"

if [ ! -f "$B/sdl/include-config-/SDL2/SDL_config.h" ]; then
  "$CM" -S "$S/SDL2" -B "$B/sdl" -G 'Unix Makefiles' -DCMAKE_SYSTEM_NAME=Linux \
    -DCMAKE_SYSTEM_PROCESSOR=aarch64 -DCMAKE_C_COMPILER="$CC" \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DSDL_TEST=OFF -DSDL_TESTS=OFF
fi
if [ ! -f "$S/openssl/include/openssl/configuration.h" ]; then
  (cd "$S/openssl" && CC="$CC" AR="$W/toolchain/zig-aarch64-linux-ar" \
    RANLIB="$W/toolchain/zig-aarch64-linux-ranlib" ./Configure linux-aarch64 no-shared no-tests no-asm)
fi
if [ ! -f "$S/openssl/include/openssl/opensslv.h" ]; then
  (cd "$S/openssl" && make build_generated)
fi
if [ ! -f "$S/ffmpeg/libavutil/avconfig.h" ]; then
  mkdir -p "$B/ffmpeg-headers"
  (cd "$B/ffmpeg-headers" && "$S/ffmpeg/configure" --enable-cross-compile --target-os=linux \
    --arch=aarch64 --cc="$CC" --disable-programs --disable-doc --disable-everything \
    --enable-avcodec --enable-avutil --enable-decoder=h264 --enable-parser=h264 \
    --enable-decoder=hevc --enable-parser=hevc --enable-pic --disable-autodetect)
fi
if [ ! -f "$B/opus/libopus-zig.a" ]; then
  "$CM" -S "$S/opus" -B "$B/opus" -G 'Unix Makefiles' -DCMAKE_SYSTEM_NAME=Linux \
    -DCMAKE_SYSTEM_PROCESSOR=aarch64 -DCMAKE_C_COMPILER="$CC" \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DOPUS_BUILD_SHARED_LIBRARY=OFF -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF \
    -DOPUS_INSTALL_PKG_CONFIG_MODULE=OFF -DOPUS_INSTALL_CMAKE_CONFIG_MODULE=OFF
  "$CM" --build "$B/opus" --parallel "$JOBS"
  objects=()
  while IFS= read -r -d '' object; do objects+=("$object"); done \
    < <(find "$B/opus/CMakeFiles/opus.dir" -name '*.o' -print0)
  (cd "$ROOT" && "$ZIG/zig" ar crs "$B/opus/libopus-zig.a" "${objects[@]}")
fi

# Pull only runtime libraries already present on the X55. No system files are changed.
SYS_LIB="$SYS/usr/lib"; mkdir -p "$SYS_LIB" "$SYS/usr/include"
if [ "${X55_USE_CACHED_SYSROOT:-0}" = "1" ]; then
  for lib in libavcodec.so.63 libavutil.so.61 libswresample.so.7 libSDL2-2.0.so.0 \
    libcrypto.so.3 libdav1d.so.7 libspeex.so.1 libz.so.1 libudev.so.1 libdrm.so.2 \
    libasound.so.2 libc.so.6 libm.so.6; do
    [ -s "$SYS_LIB/$lib" ] || { echo "Cached sysroot is missing $SYS_LIB/$lib" >&2; exit 1; }
  done
  echo "Using cached X55 runtime libraries from $SYS_LIB"
else
  CONTROL="/private/tmp/cx55-%C"
  ssh -fMN -o ControlMaster=yes -o ControlPath="$CONTROL" -o ControlPersist=120 \
    -o StrictHostKeyChecking=accept-new "root@$HOST"
  close_ssh() { ssh -S "$CONTROL" -O exit "root@$HOST" >/dev/null 2>&1 || true; }
  trap close_ssh EXIT
  for lib in libavcodec.so.63 libavutil.so.61 libswresample.so.7 libSDL2-2.0.so.0 \
    libcrypto.so.3 libdav1d.so.7 libspeex.so.1 libz.so.1 libudev.so.1 libdrm.so.2 \
    libasound.so.2 libc.so.6 libm.so.6; do
    ssh -o ControlPath="$CONTROL" "root@$HOST" "cat /usr/lib/$lib" > "$SYS_LIB/$lib"
  done
  close_ssh; trap - EXIT
fi
ln -sfn libavcodec.so.63 "$SYS_LIB/libavcodec.so"; ln -sfn libavutil.so.61 "$SYS_LIB/libavutil.so"
ln -sfn libSDL2-2.0.so.0 "$SYS_LIB/libSDL2.so"; ln -sfn libcrypto.so.3 "$SYS_LIB/libcrypto.so"
rm -rf "$SYS/usr/include/opus"
ln -sfn "$S/opus/include" "$SYS/usr/include/opus"

FF="$B/ffmpeg-root"; mkdir -p "$FF/include" "$FF/lib"
ln -sfn "$S/ffmpeg/libavcodec" "$FF/include/libavcodec"; ln -sfn "$S/ffmpeg/libavutil" "$FF/include/libavutil"
ln -sfn "$B/ffmpeg-headers/libavutil/avconfig.h" "$FF/include/libavutil/avconfig.h"
ln -sfn "$SYS_LIB/libavcodec.so.63" "$FF/lib/libavcodec.so"
ln -sfn "$SYS_LIB/libavutil.so.61" "$FF/lib/libavutil.so"
ln -sfn "$SYS_LIB/libswresample.so.7" "$FF/lib/libswresample.so"

mkdir -p "$B/cmake/SDL2"
mkdir -p "$B/sdl/include"
mkdir -p "$B/sdl/include/SDL2"
for header in "$S/SDL2/include"/*.h; do
  [ "$(basename "$header")" = SDL_config.h ] || ln -sfn "$header" "$B/sdl/include/SDL2/$(basename "$header")"
done
cat > "$B/cmake/SDL2/SDL2Config.cmake" <<EOF
get_filename_component(CHIAKI_X55_ROOT "\${CMAKE_CURRENT_LIST_DIR}/../../../.." ABSOLUTE)
set(SDL2_FOUND TRUE)
set(SDL2_INCLUDE_DIRS "\${CHIAKI_X55_ROOT}/work/build/sdl/include" "\${CHIAKI_X55_ROOT}/work/src/SDL2/include" "\${CHIAKI_X55_ROOT}/work/build/sdl/include-config-/SDL2")
if(NOT TARGET SDL2::SDL2)
  add_library(SDL2::SDL2 UNKNOWN IMPORTED)
  set_target_properties(SDL2::SDL2 PROPERTIES IMPORTED_LOCATION "\${CHIAKI_X55_ROOT}/work/sysroot/usr/lib/libSDL2-2.0.so.0" INTERFACE_INCLUDE_DIRECTORIES "\${SDL2_INCLUDE_DIRS}")
endif()
EOF

"$CM" -S "$SRC" -B "$B/chiaki" -G 'Unix Makefiles' -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 -DCMAKE_C_COMPILER="$CC" \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DCMAKE_C_FLAGS='-mcpu=cortex_a55 -O2 -Wno-deprecated-declarations' \
  -DCMAKE_EXE_LINKER_FLAGS='-Wl,-rpath,/usr/lib -lm' -DCMAKE_FIND_ROOT_PATH="$SYS/usr" \
  -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
  -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
  -DCHIAKI_ENABLE_GUI=OFF -DCHIAKI_ENABLE_TESTS=OFF -DCHIAKI_ENABLE_CLI=ON \
  -DCHIAKI_ENABLE_ROCKNIX=ON -DCHIAKI_ENABLE_SETSU=OFF -DCHIAKI_ENABLE_PI_DECODER=OFF \
  -DCHIAKI_ENABLE_FFMPEG_DECODER=ON -DCHIAKI_LIB_ENABLE_OPUS=ON \
  -DFFMPEG_ROOT="$FF" -DSDL2_DIR="$B/cmake/SDL2" \
  -DOPENSSL_ROOT_DIR="$S/openssl" -DOPENSSL_INCLUDE_DIR="$S/openssl/include" \
  -DOPENSSL_CRYPTO_LIBRARY="$SYS_LIB/libcrypto.so.3" -DOPENSSL_USE_STATIC_LIBS=FALSE \
  -DOpus_INCLUDE_DIRS="$SYS/usr/include" -DOpus_LIBRARIES="$B/opus/libopus-zig.a"
"$CM" --build "$B/chiaki" --parallel "$JOBS"
install -m 0755 "$B/chiaki/rocknix/chiaki" "$OUT/chiaki"
xcrun llvm-objdump -p "$OUT/chiaki" | awk '/NEEDED|INTERP|RPATH/ {print}' > "$OUT/chiaki.needed"
{
  echo "source_commit=$(git -C "$SRC" rev-parse HEAD)"
  echo "built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "target=aarch64-linux-gnu glibc>=2.44"
  echo "ffmpeg=9.0; SDL2=2.32.10; Opus=1.6.1; OpenSSL headers=3.6.3"
  shasum -a 256 "$OUT/chiaki"
} > "$OUT/chiaki.buildinfo"
echo "Built $OUT/chiaki"; cat "$OUT/chiaki.needed"; cat "$OUT/chiaki.buildinfo"
