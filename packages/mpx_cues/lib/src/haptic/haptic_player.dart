import 'package:mpx_cues/src/haptic/haptic_kind.dart';

/// Plays haptics.
///
/// ## Contract
///
/// - Both calls return at once and never throw. Where a device has no
///   haptics, or its user turned them off, nothing happens.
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
}
