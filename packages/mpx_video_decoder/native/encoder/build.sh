#!/usr/bin/env bash
# Builds the animation encoder: src/mpx_animation.c with libvpx's VP9 encoder
# linked in, as one shared library.
#
#   [TARGET=macos-arm64|macos-x64|android-arm64|android-arm|android-x64|ios-arm64|ios-sim-arm64] \
#       native/encoder/build.sh        (default: macos-arm64)
#
# It lands in native/.build/<target>/encoder/, beside the decoder's build and
# apart from it: neither needs the other. The targets, the toolchains and the
# pinned sources are the decoder recipe's, which this file reads and never
# changes: its hash is what the published decoder libraries are matched by, so
# an encoder flag in there would take them away from every app.
#
# --enable-small makes the library an eighth smaller and was no slower. Nothing
# of FFmpeg is in it, so its licence is libvpx's own (BSD, with the patent
# grant).
set -euo pipefail

ENCODER_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Its settings, functions and toolchain; `fetch` only brings the sources.
set -- fetch
# shellcheck source=../recipe/build.sh
. "$ENCODER_HERE/../recipe/build.sh"

ENCODER="$BUILD/encoder"
WORK="$ENCODER/work"
rm -rf "$ENCODER"
mkdir -p "$WORK/build"
extract "$DL/libvpx-$LIBVPX_VERSION.tar.gz" "$WORK/src"
( cd "$WORK/build"
  "$WORK/src/configure" \
    --target="$LIBVPX_TARGET" \
    --prefix="$WORK/prefix" \
    --enable-pic --enable-static --disable-shared --enable-small \
    --disable-vp8 --disable-vp9-decoder --enable-vp9-encoder \
    --disable-examples --disable-tools --disable-docs --disable-unit-tests \
    --disable-install-bins --disable-install-docs \
    --disable-webm-io --disable-libyuv \
    --enable-multithread \
    ${LIBVPX_EXTRA[@]+"${LIBVPX_EXTRA[@]}"}
  make -j"$JOBS"
  make install )

COMMON=(-std=c11 -O2 -Wall -Wextra -Werror -fvisibility=hidden
  -I"$NATIVE/include" -I"$WORK/prefix/include"
  "$NATIVE/src/mpx_animation.c" "$WORK/prefix/lib/libvpx.a")
# Only the ABI leaves the library: libvpx's own symbols would keep code no one
# calls, and could meet those of another libvpx in the app.
APPLE=(-dynamiclib -Wl,-dead_strip "-Wl,-exported_symbol,_mpx_animation_*"
  -Wl,-install_name,@rpath/libmpx_animation.dylib
  # The Flutter tool rewrites install names to longer ones.
  -Wl,-headerpad_max_install_names)
case "$TARGET" in
  macos-*)
    ARCH=arm64; [ "$TARGET" = macos-x64 ] && ARCH=x86_64
    OUT="$ENCODER/libmpx_animation.dylib"
    clang -arch "$ARCH" -mmacosx-version-min="$MIN_MACOS" "${COMMON[@]}" "${APPLE[@]}" -o "$OUT"
    strip -x "$OUT" ;;
  ios-*)
    OUT="$ENCODER/libmpx_animation.dylib"
    "$CC" "${COMMON[@]}" "${APPLE[@]}" -o "$OUT"
    strip -x "$OUT" ;;
  android-*)
    OUT="$ENCODER/libmpx_animation.so"
    "$CC" -shared -fPIC -ffunction-sections "${COMMON[@]}" -lm \
      -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,--no-undefined \
      -Wl,-soname,libmpx_animation.so $ANDROID_LDFLAGS -o "$OUT"
    "$STRIP" --strip-unneeded "$OUT" ;;
esac

# What can be said of a library without running it.
case "$TARGET" in
  android-*)
    "$TOOLS/llvm-readelf" -lW "$OUT" | awk '$1=="LOAD" && $NF!="0x4000"{bad=1} END{exit bad}' \
      || { echo "FAIL: a LOAD segment is not aligned to 0x4000" >&2; exit 1; }
    EXPORTS="$("$NM" -D --defined-only "$OUT" | awk '{print $NF}')" ;;
  *) EXPORTS="$(nm -gjU "$OUT" | sed 's/^_//')" ;;
esac
! grep -v '^mpx_animation_' <<<"$EXPORTS" \
  || { echo "FAIL: symbols besides the ABI are exported" >&2; exit 1; }
rm -rf "$WORK"
echo "$OUT ($(wc -c <"$OUT" | tr -d ' ') bytes, $(gzip -9c "$OUT" | wc -c | tr -d ' ') compressed)"
