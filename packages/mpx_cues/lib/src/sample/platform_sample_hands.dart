import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/android/android_device_ringer.dart';
import 'package:mpx_cues/src/sample/decoded/decoded_sample_hands.dart';
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';

/// The [SampleHands] of the platform the app runs on.
abstract final class PlatformSampleHands {
  /// The hands of this platform with their defaults, or null on Windows and
  /// Linux without a [layer].
  ///
  /// Windows and Linux play through [layer], the arbiter's own
  /// (`DesktopSoundHands.layer`), and read Ogg/Opus with [codec] where it is
  /// given. A host that wants other than the defaults creates
  /// [DecodedSampleHands] over a [SampleOutput].
  static SampleHands? forPlatform({
    SoundDeviceLayer? layer,
    OggOpusCodec? codec,
  }) {
    if (layer != null) {
      return DecodedSampleHands(SampleOutput.mixed(layer, codec: codec));
    }
    if (SampleOutput.inBrowser() case final output?) {
      return DecodedSampleHands(output);
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS ||
      TargetPlatform.macOS => DecodedSampleHands(SampleOutput.prepared()),
      TargetPlatform.android => DecodedSampleHands(
        SampleOutput.pooled(),
        ringer: AndroidDeviceRinger(),
      ),
      _ => null,
    };
  }
}
