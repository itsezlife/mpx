#!/bin/sh
# Copies the parts of the codec's sources that hook/build.dart compiles (every
# .c file there) into native/third_party, unchanged, from the release archives named below. Run it
# from the package directory after a change to a version here.
set -eu

BASE=https://downloads.xiph.org/releases
OPUS=opus-1.6.1
OPUS_SHA=6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
OGG=libogg-1.3.6
OGG_SHA=83e6704730683d004d20e21b8f7f55dcb3383cdf84c0daedf30bde175f774638
OPUSFILE=opusfile-0.12
OPUSFILE_SHA=118d8601c12dd6a44f52423e68ca9083cc9f2bfe72da7a8c1acb22a80ae3550b

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
out=$PWD/native/third_party

fetch() { # <directory> <name> <sha256>
  curl -fsSL "$BASE/$1/$2.tar.gz" -o "$work/$2.tar.gz"
  echo "$3  $work/$2.tar.gz" | shasum -a 256 -c -
  tar xzf "$work/$2.tar.gz" -C "$work"
}

copy() { # <from> <to> <file>...
  from=$1 to=$2
  shift 2
  mkdir -p "$to"
  for file in "$@"; do cp "$from/"$file "$to/"; done
}

fetch opus "$OPUS" "$OPUS_SHA"
fetch ogg "$OGG" "$OGG_SHA"
fetch opus "$OPUSFILE" "$OPUSFILE_SHA"
rm -rf "$out"

# libopus: the float build in plain C. The neural extensions (dnn), the
# fixed-point build and the per-processor files are left out.
copy "$work/$OPUS" "$out/opus" COPYING
copy "$work/$OPUS/include" "$out/opus/include" '*.h'
for part in celt silk silk/float src; do
  copy "$work/$OPUS/$part" "$out/opus/$part" '*.h' '*.c'
done
# Programs, and the encoders of surround sound.
(cd "$out/opus" && rm -f celt/opus_custom_demo.c celt/mini_kfft.c \
  src/*_demo.c src/*_compare.c src/*_projection_*.c src/mapping_matrix.* \
  src/opus_multistream_encoder.c)

copy "$work/$OGG" "$out/ogg" COPYING
copy "$work/$OGG/include/ogg" "$out/ogg/include/ogg" ogg.h os_types.h
copy "$work/$OGG/src" "$out/ogg/src" framing.c bitwise.c crctable.h

# opusfile without its network part.
copy "$work/$OPUSFILE" "$out/opusfile" COPYING
copy "$work/$OPUSFILE/include" "$out/opusfile/include" opusfile.h
copy "$work/$OPUSFILE/src" "$out/opusfile/src" \
  info.c internal.c internal.h opusfile.c stream.c
