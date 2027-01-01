import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/speech/clip_file.dart';
import 'package:mpx_core/src/speech/clip_sounds.dart';

/// What a [ClipSounds] contract run needs.
final class ClipSoundsHarness {
  /// Creates a harness around [sounds].
  const ClipSoundsHarness({
    required this.sounds,
    required this.clip,
    required this.broken,
    this.mimeType = 'video/mp4',
    this.length,
    this.dispose,
  });

  /// The implementation under test.
  final ClipSounds sounds;

  /// A file of [mimeType] with a sound track; called for each open.
  final ClipFile Function() clip;

  /// A file of [mimeType] that cannot be read.
  final ClipFile Function() broken;

  /// What the files are.
  final String mimeType;

  /// How long the sound of [clip] is, within a tenth of a second; null when
  /// that is not checked.
  final Duration? length;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [ClipSounds] meets; see its documentation. Where the
/// platform reads no such file only the refusal is checked.
abstract final class ClipSoundsContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<ClipSoundsHarness> Function() create) {
    group('ClipSounds contract', () {
      late ClipSoundsHarness harness;
      late ClipSounds sounds;

      setUp(() async {
        harness = await create();
        sounds = harness.sounds;
      });
      tearDown(() => harness.dispose?.call());

      Matcher failsWith(String code) => throwsA(
        isA<ClipSoundFailed>().having((failed) => failed.code, 'code', code),
      );

      /// Whether the platform reads none, which is checked instead.
      Future<bool> isRefused() async {
        if (sounds.supports(harness.mimeType)) return false;
        await expectLater(
          sounds.open(harness.clip(), mimeType: harness.mimeType),
          failsWith(ClipSoundFailed.unsupported),
        );
        return true;
      }

      test('refuses what it does not support', () async {
        expect(sounds.supports('text/plain'), isFalse);
        await expectLater(
          sounds.open(harness.clip(), mimeType: 'text/plain'),
          failsWith(ClipSoundFailed.unsupported),
        );
      });

      test('reads a sound in pieces to its end', () async {
        if (await isRefused()) return;
        final file = harness.clip();
        final sound = await sounds.open(file, mimeType: harness.mimeType);
        expect(sound.sampleRate, greaterThan(0));
        expect(sound.channels, greaterThan(0));
        const most = 1000;
        var count = 0;
        while (true) {
          final piece = await sound.read(most);
          if (piece.isEmpty) break;
          expect(piece.length % sound.channels, 0);
          expect(piece.length, lessThanOrEqualTo(most * sound.channels));
          expect(piece.every((sample) => sample.abs() <= 1), isTrue);
          count += piece.length ~/ sound.channels;
        }
        expect(await sound.read(most), isEmpty);
        expect(count, greaterThan(0));
        if (harness.length case final length?) {
          expect(
            count / sound.sampleRate,
            closeTo(length.inMicroseconds / 1e6, 0.1),
          );
        }
        await sound.close();
        expect(file.isReleased, isFalse);
      });

      test('closed, it reads no more, and closes once', () async {
        if (await isRefused()) return;
        final sound = await sounds.open(
          harness.clip(),
          mimeType: harness.mimeType,
        );
        await sound.close();
        await sound.close();
        await expectLater(
          () async => sound.read(100),
          throwsA(isA<StateError>()),
        );
      });

      test('a file it cannot read fails', () async {
        if (await isRefused()) return;
        await expectLater(
          sounds
              .open(harness.broken(), mimeType: harness.mimeType)
              .then((sound) => sound.read(100)),
          throwsA(isA<ClipSoundFailed>()),
        );
      });
    });
  }
}
