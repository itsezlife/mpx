@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/clip/mp4_sound_track.dart';

void main() {
  Uint8List file(String path) => File(path).readAsBytesSync();
  Uint8List clip(String name) => file('test/files/clip_sounds/$name');

  test('says the rate of the first sound track', () {
    for (final (name, rate) in [
      ('mark_48000.mp4', 48000),
      ('mark_44100_stereo.mp4', 44100),
      ('round_apple.mp4', 48000),
      ('begins_late.mp4', 48000),
    ]) {
      expect(Mp4SoundTrack.isMp4(clip(name)), isTrue, reason: name);
      expect(Mp4SoundTrack.of(clip(name))?.sampleRate, rate, reason: name);
    }
    expect(Mp4SoundTrack.of(file('test/files/round.mp4'))?.sampleRate, 16000);
  });

  test('a picture alone has tracks and no sound', () {
    expect(Mp4SoundTrack.of(clip('no_sound.mp4')), isNull);
    expect(Mp4SoundTrack.hasTracks(clip('no_sound.mp4')), isTrue);
  });

  test('other files are none', () {
    for (final path in ['chord.mp3', 'song.flac', 'song.ogg']) {
      expect(Mp4SoundTrack.isMp4(file('example/assets/$path')), isFalse);
    }
    expect(Mp4SoundTrack.isMp4(Uint8List(0)), isFalse);
    expect(Mp4SoundTrack.isMp4(Uint8List(64)), isFalse);
  });

  test('a file cut anywhere throws nothing', () {
    final whole = clip('mark_48000.mp4');
    for (var length = 0; length < 4000; length++) {
      final cut = Uint8List.sublistView(whole, 0, length);
      Mp4SoundTrack.of(cut);
      Mp4SoundTrack.hasTracks(cut);
    }
  });
}
