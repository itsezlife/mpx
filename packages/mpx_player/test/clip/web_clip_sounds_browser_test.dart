@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import '../web/page_media.dart';
import 'clip_sound_checks.dart';

/// The browser's own decoder.
void main() {
  Uri at(String name) => Uri.base.resolve('/files/clip_sounds/$name');
  final files = <String, Uint8List>{};
  setUpAll(() async {
    for (final name in ClipSoundChecks.files) {
      files[name] = await PageMedia.read('${at(name)}');
    }
  });

  final sounds = PlatformClipSounds();
  ClipSoundChecks.run(
    sounds: sounds,
    clip: (name) => ClipFile(
      read: () async => files[name]!,
      path: '${PageMedia.urlOf(files[name]!, type: 'video/mp4')}',
    ),
    bytes: (name) => files[name]!,
    waitsForTheSound: false,
  );

  test('this browser reads an MP4', () {
    expect(sounds.supports('video/mp4'), isTrue);
  });

  test('the bytes of a clip stay its own', () async {
    final bytes = Uint8List.fromList(files['mark_48000.mp4']!);
    for (var i = 0; i < 2; i++) {
      final sound = await sounds.open(
        ClipFile.bytes(bytes),
        mimeType: 'video/mp4',
      );
      expect(await sound.read(100), hasLength(100));
      await sound.close();
    }
    expect(bytes, files['mark_48000.mp4']);
  });

  test('an address that answers nothing is unreadable', () async {
    await expectLater(
      sounds.open(
        ClipFile(read: () async => Uint8List(0), path: '${at('none.mp4')}'),
        mimeType: 'video/mp4',
      ),
      throwsA(
        isA<ClipSoundFailed>().having(
          (failed) => failed.code,
          'code',
          ClipSoundFailed.unreadable,
        ),
      ),
    );
  });

  test('a sound that is no MP4 comes at 48 kHz', () async {
    final sound = await sounds.open(
      ClipFile.bytes(PageMedia.tone(length: const Duration(seconds: 1))),
      mimeType: 'audio/wav',
    );
    expect(sound.sampleRate, 48000);
    var count = 0;
    while (true) {
      final piece = await sound.read(5000);
      if (piece.isEmpty) break;
      count += piece.length;
    }
    expect(count, closeTo(48000, 480));
    await sound.close();
  });
}
