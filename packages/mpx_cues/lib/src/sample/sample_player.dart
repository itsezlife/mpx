import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// Plays short sounds: a tick, the sound of a notice, a tone being chosen.
///
/// Every play files a passing claim with the app's `SoundArbiter`. It never
/// displaces what plays or records, and it makes no sound where the arbiter
/// says no.
///
/// ## Contract
///
/// - Nothing is thrown and no future fails. What went wrong is in the
///   diagnostics; the caller only sees [SampleEnd.silent].
/// - A sample that is not loaded makes no sound. Its [play] loads it, so a
///   load that failed is tried again.
/// - Two plays are two sounds, of the same sample too, as far as the
///   platform's number of voices goes.
/// - There is no playback rate.
///
/// `SamplePlayerContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class SamplePlayer {
  /// Reads [source] so that a play starts at once. Completes when it is
  /// loaded or could not be; see [isLoaded]. Harmless when it is loaded
  /// already.
  Future<void> load(SampleSource source);

  /// Whether [source] would sound now.
  bool isLoaded(SampleSource source);

  /// Forgets [source] and ends its sounds.
  void unload(SampleSource source);

  /// Plays [source] at [volume], from 0 to 1.
  SamplePlayback play(
    SampleSource source, {
    double volume = 1,
    SampleUse use = SampleUse.feedback,
  });
}

/// What a sample is played for.
enum SampleUse {
  /// Feedback of the interface: a tick, a message sent.
  feedback,

  /// The sound of a notice shown inside the app.
  notification,

  /// The user asked to hear it, as when choosing a tone: the ringer and the
  /// quiet mode of the device do not silence it.
  askedFor;

  /// The kind of the claim it files.
  SoundKind get claim => switch (this) {
    feedback || askedFor => SoundKind.shortSound,
    notification => SoundKind.notificationSound,
  };
}

/// One play of a sample.
abstract interface class SamplePlayback {
  /// How it ended. Completes when the sound is over, and at once when there
  /// was none.
  Future<SampleEnd> get ended;

  /// Ends the sound. Harmless when it is over.
  void stop();
}

/// How a [SamplePlayback] ended.
enum SampleEnd {
  /// It was played to its end.
  finished,

  /// It was cut short: stopped, unloaded, or its voice taken by a newer one.
  stopped,

  /// It made no sound.
  silent,
}
