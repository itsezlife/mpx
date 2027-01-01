@TestOn('vm')
library;

import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import 'clip_sound_checks.dart';

/// The system's own decoder on the machine the tests run on.
void main() {
  const folder = 'test/files/clip_sounds';
  final sounds = PlatformClipSounds();

  ClipFile fileAt(String path) =>
      ClipFile(read: () => File(path).readAsBytes(), path: path);

  ClipSoundChecks.run(
    sounds: sounds,
    clip: (name) => fileAt(File('$folder/$name').absolute.path),
    bytes: (name) => File('$folder/$name').readAsBytesSync(),
  );

  final skip = sounds.supports('video/mp4')
      ? null
      : 'no decoder on this system';

  test('Linux has no decoder', () {
    expect(sounds.supports('video/mp4'), isFalse);
  }, skip: Platform.isLinux ? null : 'not Linux');

  group('a file of this device', skip: skip, () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('clip_test_'));
    tearDown(() => directory.deleteSync(recursive: true));

    Future<int> lengthOf(ClipSound sound) async {
      var count = 0;
      while (true) {
        final piece = await sound.read(4096);
        if (piece.isEmpty) return count;
        count += piece.length ~/ sound.channels;
      }
    }

    test('needs no name that says what it is', () async {
      for (final name in ['4f2a', 'clip.bin', 'один два.mp4']) {
        final path = '${directory.path}/$name';
        File('$folder/mark_48000.mp4').copySync(path);
        final sound = await sounds.open(fileAt(path), mimeType: 'video/mp4');
        expect(await lengthOf(sound), closeTo(3 * 48000, 4800));
        await sound.close();
        expect(File(path).existsSync(), isTrue);
      }
    });

    test('that is not there is unreadable', () async {
      await expectLater(
        sounds.open(
          fileAt('${directory.path}/none.mp4'),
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

    test('deleted while it is read, it ends or fails', () async {
      final path = '${directory.path}/clip.mp4';
      File('$folder/mark_48000.mp4').copySync(path);
      final sound = await sounds.open(fileAt(path), mimeType: 'video/mp4');
      expect(await sound.read(4096), isNotEmpty);
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // Windows keeps a file that is open.
        expect(Platform.isWindows, isTrue);
      }
      try {
        expect(await lengthOf(sound), greaterThan(0));
      } on ClipSoundFailed catch (failed) {
        expect(failed.code, ClipSoundFailed.unreadable);
      }
      await sound.close();
    });

    test('closed, it can be deleted and nothing of it is left', () async {
      Set<String> left() => {
        for (final entry in Directory.systemTemp.listSync())
          if (entry.path.contains('mpx_clip_sound_')) entry.path,
      };
      final before = left();
      final path = '${directory.path}/clip';
      File('$folder/mark_48000.mp4').copySync(path);
      for (final file in [
        fileAt(path),
        ClipFile.bytes(File(path).readAsBytesSync()),
      ]) {
        final sound = await sounds.open(file, mimeType: 'video/mp4');
        await sound.read(100);
        await sound.close();
      }
      await expectLater(
        sounds.open(
          ClipFile.bytes(File(path).readAsBytesSync().sublist(4000)),
          mimeType: 'video/mp4',
        ),
        throwsA(isA<ClipSoundFailed>()),
      );
      File(path).deleteSync();
      expect(left().difference(before), isEmpty);
    });

    test('is read on another isolate as well', () async {
      final path = File('$folder/mark_48000.mp4').absolute.path;
      final count = await Isolate.run(() async {
        final sound = await PlatformClipSounds().open(
          ClipFile(read: () => File(path).readAsBytes(), path: path),
          mimeType: 'video/mp4',
        );
        final piece = await sound.read(1000);
        await sound.close();
        return piece.length;
      });
      expect(count, 1000);
    });

    test('of sound alone is read as well', () async {
      for (final (name, type) in [
        ('chord.m4a', 'audio/mp4'),
        ('chord.mp3', 'audio/mpeg'),
        ('song.flac', 'audio/flac'),
      ]) {
        final sound = await sounds.open(
          fileAt(File('example/assets/$name').absolute.path),
          mimeType: type,
        );
        expect(
          await lengthOf(sound) / sound.sampleRate,
          closeTo(12, 0.1),
          reason: name,
        );
        await sound.close();
      }
    });
  });
}
