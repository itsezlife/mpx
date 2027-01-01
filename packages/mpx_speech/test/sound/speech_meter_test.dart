import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/mpx_speech.dart';

/// A tone of [seconds] whose loudest sample is [peak].
Float32List _tone(double seconds, double peak) => Float32List.fromList([
  for (var i = 0; i < (seconds * 16000).round(); i++)
    peak * math.sin(2 * math.pi * 400 * i / 16000),
]);

void main() {
  const second = Duration(seconds: 1);

  test('speech stands out from a quiet room, with a little around it', () {
    // Frames are 480 samples: the tone is in the frames 50 to 99, and seven
    // more belong to it on each side.
    final meter = SpeechMeter()
      ..add(_tone(1.5, .001))
      ..add(_tone(1.5, .3))
      ..add(_tone(1.5, .001));
    expect(meter.spans, [(start: 43 * 480, end: 107 * 480)]);
    expect(meter.speech, const Duration(milliseconds: 64 * 30));
  });

  test('two words are one span when they are close, and two when not', () {
    final close = SpeechMeter();
    final apart = SpeechMeter();
    for (final (meter, pause) in [(close, .3), (apart, .9)]) {
      [
        _tone(.9, 0),
        _tone(.3, .2),
        _tone(pause, 0),
        _tone(.3, .2),
        _tone(.9, 0),
      ].forEach(meter.add);
    }
    expect(close.spans, hasLength(1));
    expect(apart.spans, hasLength(2));
  });

  test('silence, a whisper of noise and a steady hum are no speech', () {
    for (final sound in [
      Float32List(32000),
      // Peaks at -60 dBFS, in turns with silence.
      for (final part in [_tone(1, .001)])
        Float32List.fromList([...part, ...Float32List(16000)]),
      _tone(2, .3),
    ]) {
      expect((SpeechMeter()..add(sound)).speech, Duration.zero);
    }
    expect(SpeechMeter().speech, Duration.zero);
    expect(SpeechMeter().spans, isEmpty);
  });

  test('a hum has no speech in it, and is not silent', () {
    expect((SpeechMeter()..add(_tone(1, .3))).isSilent, isFalse);
    expect((SpeechMeter()..add(_tone(1, .001))).isSilent, isTrue);
    expect(SpeechMeter().isSilent, isTrue);
  });

  test('it does not matter how a sound is cut, nor in which numbers', () {
    final sound = Float32List.fromList([
      ..._tone(1, 0),
      ..._tone(1, .5),
      ..._tone(1, 0),
    ]);
    final whole = SpeechMeter()..add(sound);
    final cut = SpeechMeter();
    for (var at = 0; at < sound.length; at += 701) {
      cut.add(sound.sublist(at, math.min(at + 701, sound.length)));
    }
    final integers = SpeechMeter()
      ..addIntegers(
        Int16List.fromList([for (final s in sound) (s * 32767).round()]),
      );
    expect(whole.spans, isNotEmpty);
    expect(cut.spans, whole.spans);
    expect(integers.spans, whole.spans);
  });

  group('the speech alone', () {
    // Each sample says where it is.
    final sound = Float32List.fromList([
      for (var i = 0; i < 64000; i++)
        switch (i ~/ 16000) {
          1 || 3 => (i.isEven ? 1 : -1) * (.5 + i / 1e6),
          _ => 0,
        },
    ]);
    final meter = SpeechMeter()..add(sound);

    List<double> expected(int most) => [
      for (final (:start, :end) in meter.spans) ...sound.sublist(start, end),
    ].take(most).toList();

    test('is taken out of the pieces, wherever they are cut', () {
      for (final size in [64000, 16000, 7777, 100]) {
        final pieces = [
          for (var at = 0; at < sound.length; at += size)
            sound.sublist(at, math.min(at + size, sound.length)),
        ];
        expect(meter.speechIn(pieces), expected(64000), reason: '$size');
        final some = meter.speechIn(pieces, most: second);
        expect(some, expected(16000), reason: '$size');
        expect(some, hasLength(16000));
      }
    });

    test('is nothing where nobody speaks', () {
      final silent = Float32List(16000);
      expect((SpeechMeter()..add(silent)).speechIn([silent]), isEmpty);
    });
  });
}
