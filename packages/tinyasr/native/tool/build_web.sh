#!/bin/sh
# Builds the two WebAssembly modules from native/:
#
#   lib/assets/tinyasr.wasm              one thread; an asset of the package
#   native/.build/tinyasr-threads.wasm   threads, for a page that is isolated;
#                                        a release file, served by the host
#
# Run from the package directory. lib/assets/tinyasr.wasm is committed from the
# artifact of .github/workflows/tinyasr.yml, never from a local build.
#
# Both need SIMD, which every browser of the last years has. rustup downloads
# the two toolchains named here when they are missing and changes no other.
set -eu

STABLE=1.99.1
# Shared memory needs the standard library rebuilt with atomics, which only a
# nightly can do. Pinned to a date: nightlies break.
NIGHTLY=nightly-2026-12-15
TARGET=wasm32-unknown-unknown

rustup toolchain install "$STABLE" --profile minimal --target "$TARGET" \
  --no-self-update
rustup toolchain install "$NIGHTLY" --profile minimal --target "$TARGET" \
  --component rust-src --no-self-update

package=$PWD
# What tinyasr_web_sources() answers.
TINYASR_SOURCE_HASH=$(dart native/tool/source_hash.dart)
export TINYASR_SOURCE_HASH
build=$package/native/.build
mkdir -p "$build" lib/assets

# The flags, one to a line. The paths of the machine stay out of the file, so
# that two machines give the same one.
flags() { # <toolchain> <flag>...
  toolchain=$1
  shift
  for flag in "$@"; do printf '%s\037' "$flag"; done
  printf '%s\037%s\037%s' \
    "--remap-path-prefix=$package/native=tinyasr" \
    "--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=cargo" \
    "--remap-path-prefix=$(rustup run "$toolchain" rustc --print sysroot)=rust"
}

export CARGO_ENCODED_RUSTFLAGS
CARGO_ENCODED_RUSTFLAGS=$(flags "$STABLE" -Ctarget-feature=+simd128)
rustup run "$STABLE" cargo build --release --locked --target "$TARGET" \
  --manifest-path native/Cargo.toml --target-dir "$build/web"
cp "$build/web/$TARGET/release/tinyasr_ffi.wasm" lib/assets/tinyasr.wasm

# The page makes the memory, with these limits: 64 MiB at first, 1 GiB at most.
# A worker sets its own stack pointer and thread-local storage.
CARGO_ENCODED_RUSTFLAGS=$(flags "$NIGHTLY" \
  -Ctarget-feature=+simd128,+atomics,+bulk-memory,+mutable-globals \
  -Clink-arg=--shared-memory -Clink-arg=--import-memory \
  -Clink-arg=--initial-memory=67108864 -Clink-arg=--max-memory=1073741824 \
  -Clink-arg=--export=__wasm_init_tls -Clink-arg=--export=__tls_size \
  -Clink-arg=--export=__tls_align -Clink-arg=--export=__stack_pointer)
rustup run "$NIGHTLY" cargo build --release --locked --target "$TARGET" \
  -Z build-std=std,panic_abort \
  --manifest-path native/Cargo.toml --target-dir "$build/web-threads"
cp "$build/web-threads/$TARGET/release/tinyasr_ffi.wasm" \
  "$build/tinyasr-threads.wasm"

ls -l lib/assets/tinyasr.wasm "$build/tinyasr-threads.wasm"
