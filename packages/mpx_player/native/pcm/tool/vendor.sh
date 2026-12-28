#!/bin/sh
# Copies the speech time-stretch that hook/build.dart compiles into
# native/pcm/third_party, unchanged, from the commit named below. Run it from
# the package directory after a change to the commit here.
set -eu

COMMIT=b93885dcb70aae50c6f76b0fe4e0868f029a077e
BASE=https://raw.githubusercontent.com/waywardgeek/sonic/$COMMIT

out=$PWD/native/pcm/third_party/sonic
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fetch() { # <file> <sha256>
  curl -fsSL "$BASE/$1" -o "$work/$1"
  echo "$2  $work/$1" | shasum -a 256 -c -
}

fetch sonic.c 4a21d8086f844e3e68cb4f85961623a69d35da8ca93cf6ea704ccd125e64eaf5
fetch sonic.h a2fc087b68c25141e2fb7ab56e71b111bee79cf311fcc850d492eb574c0eeffe
fetch LICENSE cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30
rm -rf "$out"
mkdir -p "$out"
cp "$work/sonic.c" "$work/sonic.h" "$work/LICENSE" "$out/"
