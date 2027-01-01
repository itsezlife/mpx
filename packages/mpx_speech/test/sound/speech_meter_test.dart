import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/src/sound/speech_meter.dart';

void main() {
  Int16List sound(double seconds, double Function(double time) level) =>
      Int16List.fromList([
        for (var i = 0; i < seconds * 16000; i++)
          (math.sin(i * .2) * 32767 * level(i / 16000)).round(),
      ]);

  test('finds who speaks above a noise', () {
    final meter = SpeechMeter()
      ..add(sound(10, (time) => time >= 4 && time < 6 ? .2 : .005));
    final [range] = meter.spoken();
    // With 210 ms on each side.
    expect(range.start / 16000, closeTo(3.79, .04));
    expect(range.end / 16000, closeTo(6.21, .04));
    expect(meter.speech, range.end - range.start);
    expect(meter.isQuiet(0, 60000), isTrue);
    expect(meter.isQuiet(0, 70000), isFalse);
    expect(meter.isQuiet(100000, 160000), isTrue);
    expect(meter.isSilent, isFalse);
  });

  test('gives the first of it when asked for less', () {
    final meter = SpeechMeter()
      ..add(sound(20, (time) => time.floor() % 4 == 2 ? .2 : 0));
    final some = meter.spoken(most: 30000);
    expect(some, hasLength(2));
    expect(some.fold(0, (sum, range) => sum + range.end - range.start), 30000);
    expect(meter.spoken(), hasLength(5));
  });

  test('hears nobody in silence, a faint noise or an even one', () {
    for (final level in [0.0, .001, .3]) {
      final meter = SpeechMeter()..add(sound(5, (_) => level));
      expect(meter.speech, 0, reason: '$level');
      expect(meter.isSilent, level < .01);
    }
    expect(SpeechMeter().spoken(), isEmpty);
  });

  test('hears the same however it is cut', () {
    final whole = sound(6, (time) => time % 2 < 1 ? .2 : .004);
    final meter = SpeechMeter()..add(whole);
    final cut = SpeechMeter();
    for (var at = 0; at < whole.length; at += 333) {
      cut.add(whole.sublist(at, math.min(at + 333, whole.length)));
    }
    expect(cut.spoken(), meter.spoken());
  });
}
