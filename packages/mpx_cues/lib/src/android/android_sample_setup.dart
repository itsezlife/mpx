import 'package:meta/meta.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';

/// What Android takes a sample for. It decides which volume the buttons change
/// while it sounds, where it is heard, and what the ringer and Do Not Disturb
/// do to it by themselves.
///
/// The [value] is one of the system's numbers for a usage (`AudioAttributes`),
/// so a host may name one that has no name here.
extension type const AndroidSampleUsage(int value) {
  /// The app's media.
  static const AndroidSampleUsage media = AndroidSampleUsage(1);

  /// An alarm: heard with the ringer off, at the volume of alarms.
  static const AndroidSampleUsage alarm = AndroidSampleUsage(4);

  /// A notification.
  static const AndroidSampleUsage notification = AndroidSampleUsage(5);

  /// Feedback of the interface, beside the system's own.
  static const AndroidSampleUsage sonification = AndroidSampleUsage(13);
}

/// How samples are played on Android: a plain value a host may replace.
@immutable
final class AndroidSampleSetup {
  /// Creates a setup.
  const AndroidSampleSetup({
    this.feedback = AndroidSampleUsage.sonification,
    this.notification = AndroidSampleUsage.notification,
    this.askedFor = AndroidSampleUsage.alarm,
    this.streams = 5,
    this.largestPooled = 1024 * 1024,
  }) : assert(streams > 0, 'a pool plays something');

  /// What a [SampleUse.feedback] is taken for. The pool of short samples plays
  /// as this; every other usage plays on a player of its own, which starts
  /// later.
  final AndroidSampleUsage feedback;

  /// What a [SampleUse.notification] is taken for. A sample too long for the
  /// pool waits ready to be played as this.
  final AndroidSampleUsage notification;

  /// What a [SampleUse.askedFor] is taken for.
  final AndroidSampleUsage askedFor;

  /// How many samples the pool plays at once; the oldest ends for one more. By
  /// default the voices of `SamplePolicies.android`, and one that fades out.
  final int streams;

  /// The largest sample the pool takes, in bytes of its sound decoded: two per
  /// frame and channel. The system cuts a longer one at the default, a
  /// megabyte, so a larger value here loses the end of a sample.
  final int largestPooled;

  /// What a sample played for [use] is taken for.
  AndroidSampleUsage usageOf(SampleUse use) => switch (use) {
    SampleUse.feedback => feedback,
    SampleUse.notification => notification,
    SampleUse.askedFor => askedFor,
  };
}
