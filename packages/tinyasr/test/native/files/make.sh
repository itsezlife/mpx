#!/bin/sh
# Makes the small libraries here, each exporting `tinyasr_one` and
# `tinyasr_two` and keeping `tinyasr_hidden` to itself. Run on a Mac, in this
# folder, with the Android NDK as NDK and a Rust toolchain (for its linker).
set -eu
bin=$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin
lld=$(find "$(rustc --print sysroot)" -name rust-lld | head -1)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/a.c" <<'C'
#define HIDDEN __attribute__((visibility("hidden"), noinline))
HIDDEN int tinyasr_hidden(int a) { return a * 7; }
int tinyasr_one(int a) { return tinyasr_hidden(a); }
int tinyasr_two(int a) { return tinyasr_hidden(a) + 1; }
C
c="-O1 -nostdlib"
"$bin/aarch64-linux-android24-clang" $c -shared -s "$work/a.c" -o elf64.so
"$bin/armv7a-linux-androideabi24-clang" $c -shared -s "$work/a.c" -o elf32.so
clang -O1 -arch arm64 -dynamiclib -Wl,-x "$work/a.c" -o macho.dylib
"$bin/clang" -O1 -target x86_64-pc-windows-msvc -c "$work/a.c" -o "$work/a.obj"
"$lld" -flavor link /dll /noentry /export:tinyasr_one /export:tinyasr_two \
  "/out:$work/pe.dll" "/implib:$work/pe.lib" "$work/a.obj"
cp "$work/pe.dll" .
"$bin/clang" $c -target wasm32 -c "$work/a.c" -o "$work/a.o"
"$lld" -flavor wasm --no-entry --export=tinyasr_one --export=tinyasr_two \
  "$work/a.o" -o module.wasm
