import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The [ClipSounds] contract and what the files of `test/files/clip_sounds` tell
/// beyond it, for every system: each has a tone of 1 kHz from a known time on,
/// with silence before it.
abstract final class ClipSoundChecks {
  /// The files it asks for, without their folder.
  static const List<String> files = [
    'begins_late.mp4',
    'he_aac.m4a',
    'mark_44100_stereo.mp4',
    'mark_48000.mp4',
    'mark_six_channels.mp4',
    'no_sound.mp4',
    'round_apple.mp4',
  ];

  /// How far from its time a tone may be: an encoder's priming that stays in,
  /// 21 to 48 ms, is more.
  static const double _near = 0.015;

  /// Runs it as test groups. [clip] lends a file as the platform finds it, and
  /// [bytes] gives what is in it. [waitsForTheSound] is false where a track that
  /// begins late is heard from its own start.
  static void run({
    required ClipSounds sounds,
    required ClipFile Function(String name) clip,
    required Uint8List Function(String name) bytes,
    bool waitsForTheSound = true,
  }) {
    final noise = Uint8List.fromList([
      for (var i = 0, next = 1; i < 20000; i++)
        (next = (next * 75 + 74) % 65537) & 0xff,
    ]);

    ClipSoundsContract.run(
      () => ClipSoundsHarness(
        sounds: sounds,
        clip: () => clip('mark_48000.mp4'),
        broken: () => ClipFile.bytes(noise),
        length: const Duration(seconds: 3),
      ),
    );

    final skip = sounds.supports('video/mp4')
        ? null
        : 'no decoder on this system';

    Matcher failsWith(String code) => throwsA(
      isA<ClipSoundFailed>().having((failed) => failed.code, 'code', code),
    );

    Future<({ClipSound sound, List<double> samples})> heard(
      ClipFile file, {
      String mimeType = 'video/mp4',
      int pieces = 4096,
    }) async {
      final sound = await sounds.open(file, mimeType: mimeType);
      final samples = <double>[];
      while (true) {
        final piece = await sound.read(pieces);
        if (piece.isEmpty) break;
        samples.addAll(piece);
      }
      await sound.close();
      return (sound: sound, samples: samples);
    }

    /// The samples of one channel.
    List<double> channel(List<double> samples, int channels, int index) => [
      for (var i = index; i < samples.length; i += channels) samples[i],
    ];

    /// When the tone begins, in seconds.
    double onset(List<double> samples, int rate) =>
        samples.indexWhere((sample) => sample.abs() > 0.2) / rate;

    /// The pitch between 1.5 and 2.5 seconds.
    double pitch(List<double> samples, int rate) {
      var crossings = 0;
      for (var i = rate * 3 ~/ 2; i < rate * 5 ~/ 2; i++) {
        if (samples[i] < 0 && samples[i + 1] >= 0) crossings++;
      }
      return crossings.toDouble();
    }

    /// The root of the mean square of the same second.
    double loudness(List<double> samples, int rate) {
      var sum = 0.0;
      for (var i = rate * 3 ~/ 2; i < rate * 5 ~/ 2; i++) {
        sum += samples[i] * samples[i];
      }
      return math.sqrt(sum / rate);
    }

    group('the sound of a clip', skip: skip, () {
      for (final (name, mimeType, rates, shapes, near) in [
        ('mark_48000.mp4', 'video/mp4', const {48000}, const {1}, _near),
        ('mark_44100_stereo.mp4', 'video/mp4', const {44100}, const {2}, _near),
        ('round_apple.mp4', 'video/mp4', const {48000}, const {1}, _near),
        // The rate of its coded half or of the whole; a decoder may make two
        // channels of one before it knows better; and its priming is told in a
        // way not every system reads.
        ('he_aac.m4a', 'audio/mp4', const {24000, 48000}, const {1, 2}, 0.12),
      ]) {
        test('$name has its own rate, and its tone at its time', () async {
          final (:sound, :samples) = await heard(
            clip(name),
            mimeType: mimeType,
          );
          final rate = sound.sampleRate;
          expect(rates, contains(rate));
          final channels = sound.channels;
          expect(shapes, contains(channels));
          expect(samples.length / channels / rate, closeTo(3, 0.15));
          for (var i = 0; i < channels; i++) {
            final one = channel(samples, channels, i);
            expect(onset(one, rate), closeTo(1, near), reason: 'channel $i');
            expect(pitch(one, rate), closeTo(1000, 2));
            expect(loudness(one, rate), closeTo(0.354, 0.03));
          }
          final length = sound.duration!.inMicroseconds / 1e6;
          expect(length, closeTo(3, 0.15));
        });
      }

      test('a tone of one channel in six is in the others nowhere', () async {
        final (:sound, :samples) = await heard(clip('mark_six_channels.mp4'));
        expect(sound.sampleRate, 48000);
        final all = [
          for (var i = 0; i < sound.channels; i++)
            channel(samples, sound.channels, i),
        ];
        final loud = all.where((one) => one.reduce(math.max) > 0.2).toList();
        // A system may mix them into two; what is said stays in time.
        expect(sound.channels, anyOf(2, 6));
        if (sound.channels == 6) expect(loud, hasLength(1));
        expect(onset(loud.first, 48000), closeTo(1, _near));
      });

      test(
        'a sound that begins late has silence before it',
        () async {
          final (:sound, :samples) = await heard(clip('begins_late.mp4'));
          expect(onset(samples, sound.sampleRate), closeTo(0.5, 0.03));
          expect(samples.length / sound.sampleRate, closeTo(3, 0.1));
        },
        skip: waitsForTheSound ? null : 'a browser leaves the silence out',
      );

      test('a picture alone has no sound', () async {
        await expectLater(
          sounds.open(clip('no_sound.mp4'), mimeType: 'video/mp4'),
          failsWith(ClipSoundFailed.noSound),
        );
      });

      test('a file without bytes is unreadable', () async {
        await expectLater(
          sounds.open(ClipFile.bytes(Uint8List(0)), mimeType: 'video/mp4'),
          failsWith(ClipSoundFailed.unreadable),
        );
      });

      test(
        'a file cut short gives what is there, then ends or fails',
        () async {
          final whole = bytes('mark_48000.mp4');
          final cut = Uint8List.sublistView(whole, 0, whole.length * 3 ~/ 4);
          var count = 0;
          Object? failure;
          try {
            final sound = await sounds.open(
              ClipFile.bytes(cut),
              mimeType: 'video/mp4',
            );
            try {
              while (true) {
                final piece = await sound.read(4096);
                if (piece.isEmpty) break;
                count += piece.length;
              }
            } finally {
              await sound.close();
            }
          } on ClipSoundFailed catch (error) {
            failure = error;
          }
          printOnFailure('$count samples, then $failure');
          expect(count, lessThanOrEqualTo(3.1 * 48000));
        },
      );

      test('a file without its beginning is unreadable', () async {
        final whole = bytes('mark_48000.mp4');
        await expectLater(
          sounds.open(
            ClipFile.bytes(Uint8List.sublistView(whole, whole.length ~/ 3)),
            mimeType: 'video/mp4',
          ),
          failsWith(ClipSoundFailed.unreadable),
        );
      });

      test('pieces of any size make the same sound', () async {
        final wide = await heard(clip('mark_48000.mp4'), pieces: 48000);
        final narrow = await heard(clip('mark_48000.mp4'), pieces: 1777);
        expect(narrow.samples, wide.samples);
      });

      test('reads asked for together come in their order', () async {
        final whole = await heard(clip('mark_48000.mp4'));
        final sound = await sounds.open(
          clip('mark_48000.mp4'),
          mimeType: 'video/mp4',
        );
        final pieces = await Future.wait([
          for (var i = 0; i < 5; i++) sound.read(10000),
        ]);
        expect(
          pieces.expand((piece) => piece),
          whole.samples.take(50000).toList(),
        );
        await sound.close();
      });

      test('let go in the middle, it ends what was asked before', () async {
        final sound = await sounds.open(
          clip('mark_48000.mp4'),
          mimeType: 'video/mp4',
        );
        final asked = sound.read(4096);
        final closed = sound.close();
        expect(await asked, hasLength(4096));
        await closed;
      });

      test('its type is read in any case', () async {
        expect(sounds.supports('VIDEO/MP4'), isTrue);
        final sound = await sounds.open(
          clip('mark_48000.mp4'),
          mimeType: 'Video/MP4',
        );
        await sound.close();
      });
    });
  }
}
