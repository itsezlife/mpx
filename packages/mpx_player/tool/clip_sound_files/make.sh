#!/bin/sh
# Makes the files of test/files/clip_sounds again, and the example's copy of
# them for a device, on a Mac with ffmpeg. Tones
# only: a second of silence, then 1 kHz at half of full scale, three seconds in
# all.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cd "$here/../../test/files/clip_sounds"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

tone='if(gte(t,1),0.5*sin(2*PI*1000*t),0)'
make() { ffmpeg -v error -y "$@"; }
# The picture, the sound's source, its bitrate and the file.
clip() {
  make -f lavfi -i color=c=gray:s=32x32:r=10:d=3 -itsoffset "$4" \
    -f lavfi -i "aevalsrc=$1" \
    -c:v libx264 -preset veryslow -crf 40 -pix_fmt yuv420p \
    -c:a aac -b:a "$2" -bitexact -map_metadata -1 -movflags +faststart -t 3 "$3"
}

clip "'$tone':s=48000:d=3" 96k mark_48000.mp4 0
clip "'$tone|$tone':s=44100:d=3" 128k mark_44100_stereo.mp4 0
clip "'$tone|0|0|0|0|0':c=5.1:s=48000:d=3" 192k mark_six_channels.mp4 0
# An edit list that begins with nothing: no sound for half a second.
clip "'0.5*sin(2*PI*1000*t)':s=48000:d=2.5" 96k begins_late.mp4 0.5
make -f lavfi -i color=c=gray:s=32x32:r=10:d=3 -c:v libx264 -preset veryslow \
  -crf 40 -pix_fmt yuv420p -bitexact -map_metadata -1 -movflags +faststart \
  no_sound.mp4
# The track says half the rate that the decoded sound has.
make -f lavfi -i "aevalsrc='$tone':s=48000:d=3" -bitexact "$temp/tone.wav"
afconvert -f m4af -d aach -b 32000 "$temp/tone.wav" he_aac.m4a
swift "$here/round_apple.swift" "$PWD/round_apple.mp4"
cp ./*.m* "$here/../../example/assets/clip_sounds/"
