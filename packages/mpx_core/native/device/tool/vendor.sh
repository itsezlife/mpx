#!/bin/sh
# Copies the device library that hook/build.dart compiles into
# native/device/third_party, unchanged, from the release named below. Run it
# from the package directory after a change to the version here.
set -eu

VERSION=0.11.26
HEADER_SHA=6b376c7fbb1352ba1e0e432ab66069b335ea9405e45cb6c30b97ef0f3c9c3e0e
LICENSE_SHA=457f1b500e0adf6bc059edddfa78a2f62012e7c3bb43476c20e0bd23b25ba0eb
BASE=https://raw.githubusercontent.com/mackron/miniaudio/$VERSION

out=$PWD/native/device/third_party/miniaudio
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fetch() { # <file> <sha256>
  curl -fsSL "$BASE/$1" -o "$work/$1"
  echo "$2  $work/$1" | shasum -a 256 -c -
}

fetch miniaudio.h "$HEADER_SHA"
fetch LICENSE "$LICENSE_SHA"
rm -rf "$out"
mkdir -p "$out"
cp "$work/miniaudio.h" "$work/LICENSE" "$out/"
