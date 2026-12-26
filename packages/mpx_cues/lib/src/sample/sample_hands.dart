import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/sample_policy.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// The platform side of the sample player: it opens samples and makes them
/// sound. It decides nothing, and never touches the platform's session, focus
/// or route.
///
/// ## Contract
///
/// - Nothing is thrown and no future fails.
/// - Calls are carried out in the order given, off the UI thread.
/// - A [SampleVoice] always ends, also when its sample is unloaded, when the
///   platform's sound service is lost and on [dispose].
///
/// `SampleHandsContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class SampleHands {
  /// Opens [source], anew when it was open already, and says whether it can
  /// be played.
  Future<bool> load(SampleSource source);

  /// Closes [source] and ends its voices.
  void unload(SampleSource source);

  /// Plays the open [source] at [volume], from 0 to 1. Where the platform has
  /// a volume and a rule of its own for each, [use] says which.
  SampleVoice play(
    SampleSource source, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  });

  /// What the ringer is set to. Kept up to date by the platform side, so that
  /// a play does not wait for the answer.
  RingerMode get ringer;

  /// Whether the device is in a quiet mode, as far as an app may know. Kept up
  /// to date like [ringer].
  bool get isQuiet;

  /// Closes every sample. Idempotent.
  Future<void> dispose();
}

/// A sample that sounds.
abstract interface class SampleVoice {
  /// One that made no sound.
  const factory SampleVoice.silent() = _SilentVoice;

  /// Completes when the sound is over, with false when there was none: the
  /// platform did not start it.
  Future<bool> get ended;

  /// Ends it. Harmless when it is over.
  void stop();
}

final class _SilentVoice implements SampleVoice {
  const _SilentVoice();

  @override
  Future<bool> get ended => Future.value(false);

  @override
  void stop() {}
}
