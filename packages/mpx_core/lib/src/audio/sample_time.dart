import 'package:mpx_core/src/audio/ogg_opus_codec.dart';

/// Lengths of sound in time and in samples of one channel, at
/// [OggOpusCodec.sampleRate].
///
/// Both ways go to the nearest: a number of samples is the same after both,
/// and a time is off by half a sample at most.
abstract final class SampleTime {
  /// How many samples [duration] has.
  static int samplesIn(Duration duration) =>
      (duration.inMicroseconds *
              OggOpusCodec.sampleRate /
              Duration.microsecondsPerSecond)
          .round();

  /// How long [samples] samples are.
  static Duration durationOf(int samples) => Duration(
    microseconds:
        (samples * Duration.microsecondsPerSecond / OggOpusCodec.sampleRate)
            .round(),
  );
}
