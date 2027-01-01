#!/bin/sh
# Compiles the worker of a recogniser in a page, lib/assets/tinyasr_worker.js,
# and writes the hashes of the scripts there into
# lib/src/web/tinyasr_web_build.dart. Run from the package directory after a
# change to what the worker runs, and commit both.
#
# The file is the same wherever it is compiled by the same Dart (3.11.5, the
# workflows'), and CI compiles it again to see that it is.
set -eu

out=lib/assets/tinyasr_worker.js
build=lib/src/web/tinyasr_web_build.dart

hash() { # <file>
  if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi |
    cut -d ' ' -f 1
}
note() { # <worker|thread>
  # The value is on the line after the one that names the constant.
  sed "/static const String $1 =/{n;s/'.*'/'$(hash "lib/assets/tinyasr_$1.js")'/;}" \
    "$build" > "$build.new"
  mv "$build.new" "$build"
}

# The worker starts the threads, so their hash goes into it.
note thread
dart compile js -O2 --no-source-maps -o "$out" tool/web_worker.dart
rm -f "$out.deps"
note worker
ls -l "$out"
