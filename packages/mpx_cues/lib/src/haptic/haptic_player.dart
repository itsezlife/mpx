import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_pattern.dart';

/// Plays haptics.
///
/// ## Contract
///
/// - No call waits: each returns at once and never throws. Where a device has no
///   haptics, or its user turned them off, nothing happens.
/// - A pattern is made of what [patternSupport] says. One that is never on is
///   nothing to feel, and [HapticPattern.nearest] is not felt for it either.
/// - A haptic files no claim with the `SoundArbiter`: it plays whatever the
///   arbiter says to the sound beside it. Only a `HapticPolicy` keeps it still.
///
/// `HapticPlayerContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class HapticPlayer {
  /// Says that [kind] is likely to be played within a moment, as when a drag
  /// begins, so that the platform can be ready for it. A hint: [play] needs
  /// none.
  void prepare(HapticKind kind);

  /// Plays [kind].
  void play(HapticKind kind);

  /// Plays [pattern] once, or what comes nearest: see [patternSupport].
  void playPattern(HapticPattern pattern);

  /// What becomes of a [HapticPattern] here.
  HapticPatternSupport get patternSupport;
}

/// What a [HapticPlayer] makes of a [HapticPattern]. It tells of the platform:
/// whether this device has a motor, and one with strengths, is not told.
enum HapticPatternSupport {
  /// Played as it is timed.
  timed,

  /// The platform takes none: [HapticPattern.nearest] is felt instead.
  nearest,

  /// There are no haptics.
  none,
}
