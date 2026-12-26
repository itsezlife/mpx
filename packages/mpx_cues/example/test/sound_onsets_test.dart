import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_cues_example/sound_onsets.dart';

void main() {
  const rate = 48000;

  /// A room with a hum of [noise], and at each of [at] (ms) a tick that fades
  /// within 100 ms.
  Int16List room(List<int> at, {double noise = 60}) {
    final frames = Int16List(rate);
    for (var i = 0; i < frames.length; i++) {
      var value = math.sin(i / 90) * noise;
      for (final start in at) {
        final after = i - start * rate ~/ 1000;
        if (after >= 0) {
          value += math.sin(after / 4) * 6000 * math.exp(-after / rate * 60);
        }
      }
      frames[i] = value.round();
    }
    return frames;
  }

  List<int> found(Int16List frames) => [
    for (final onset in const SoundOnsets(rate: rate).find(frames))
      onset * 1000 ~/ rate,
  ];

  test('finds where a sound begins, to a millisecond', () {
    expect(found(room([400])).single, closeTo(400, 1));
  });

  test('tells two ticks 60 ms apart', () {
    final [first, second] = found(room([400, 460]));
    expect(first, closeTo(400, 1));
    expect(second, closeTo(460, 1));
  });

  test('a quiet room has none, a loud hum neither', () {
    expect(found(room([])), isEmpty);
    expect(found(room([], noise: 3000)), isEmpty);
  });
}
