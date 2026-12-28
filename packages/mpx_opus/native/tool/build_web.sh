#!/bin/sh
# Builds the library for the web, lib/assets/mpx_opus.wasm by default, from the
# sources hook/build.dart compiles elsewhere. Run it from the package directory.
#
#   native/tool/build_web.sh [<output>]
#
# The compiler is the WASI SDK named below: unpacked in the directory
# WASI_SDK_PATH, or fetched into build/ (150 to 200 MB). Another version of it
# gives other bytes. The file in the package comes from CI
# (.github/workflows/opus_web.yml), which holds it to the sources.
set -eu

VERSION=35
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)
    HOST=x86_64-linux
    SHA=92848e3c1e3ba924d88489232ab916af7e7ff143ae9dd5f0e437ee0ba4e88d72 ;;
  Linux-aarch64)
    HOST=arm64-linux
    SHA=9f80f1cf1a9fcbcd205a9ac1f0a73b3e979b1f21a91838969429a4fd6401c76d ;;
  Darwin-arm64)
    HOST=arm64-macos
    SHA=257b6c4cf1fa06006418c59e7c53a5ccf7d7020a8f18698ddef5550c17db3109 ;;
  Darwin-x86_64)
    HOST=x86_64-macos
    SHA=6499bc021cfe4d9130505ea54e3fa2334c994db8839051fb400eefbbe55f3b52 ;;
  *) echo "No WASI SDK is named here for this host." >&2; exit 1 ;;
esac

out=${1:-lib/assets/mpx_opus.wasm}
sdk=${WASI_SDK_PATH:-build/wasi-sdk-$VERSION}
if [ ! -x "$sdk/bin/clang" ]; then
  mkdir -p build
  archive=build/wasi-sdk-$VERSION.tar.gz
  curl -fsSL -o "$archive" "https://github.com/WebAssembly/wasi-sdk/releases/download/wasi-sdk-$VERSION/wasi-sdk-$VERSION.0-$HOST.tar.gz"
  echo "$SHA  $archive" | shasum -a 256 -c -
  mkdir -p "$sdk"
  tar xzf "$archive" -C "$sdk" --strip-components 1
  rm "$archive"
fi

# What the worker calls, one flag for each.
exports=$(sed -n 's/.*[ *]\(mpx_opus_[a-z_]*\)(.*/\1/p' native/include/mpx_opus.h |
  sort -u | sed 's/^/-Wl,--export=/')
third_party=native/third_party

# The order of the files is the order in the output: the same on every host.
# shellcheck disable=SC2046,SC2086
"$sdk/bin/clang" --target=wasm32-wasip1 -mexec-model=reactor -O3 -DNDEBUG \
  -DHAVE_CONFIG_H -ffunction-sections -fdata-sections -fvisibility=hidden \
  -Inative/config -Inative/include \
  -I$third_party/opus/include -I$third_party/opus/celt \
  -I$third_party/opus/silk -I$third_party/opus/silk/float \
  -I$third_party/opus/src -I$third_party/opus \
  -I$third_party/ogg/include \
  -I$third_party/opusfile/include -I$third_party/opusfile/src \
  $(find native/src $third_party -name '*.c' | LC_ALL=C sort) \
  -Wl,--gc-sections -Wl,--strip-all \
  -Wl,--export=malloc -Wl,--export=free $exports \
  -Wl,-z,stack-size=1048576 -Wl,--stack-first \
  -o "$out"
chmod 644 "$out"
ls -l "$out"
