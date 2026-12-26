import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  test('a sample is at the time it is said to be at', () {
    for (final sample in [0, 1, 2, 7, 960, 48000, 48001, 123457, 1 << 34]) {
      expect(SampleTime.samplesIn(SampleTime.durationOf(sample)), sample);
    }
  });

  test('a second is as many samples as the rate', () {
    expect(
      SampleTime.samplesIn(const Duration(seconds: 1)),
      OggOpusCodec.sampleRate,
    );
    expect(
      SampleTime.durationOf(OggOpusCodec.sampleRate),
      const Duration(seconds: 1),
    );
  });
}
