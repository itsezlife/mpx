import 'package:meta/meta.dart';

/// The state the platform's sound rests in while nothing holds it.
enum SoundResting {
  /// Short sounds mix with other apps' sound and obey the silent switch.
  ambient,

  /// Short sounds obey the silent switch and silence other apps.
  soloAmbient,

  /// Whatever the last holder set up stays.
  unchanged,
}

/// How long the platform's sound is held after the sound ends, and what it
/// returns to.
@immutable
final class SoundHoldingPolicy {
  /// Creates a policy.
  const SoundHoldingPolicy({
    this.holdsWhilePaused = true,
    this.releaseAfterPlayback = Duration.zero,
    this.releaseAfterCapture = Duration.zero,
    this.resting = SoundResting.unchanged,
    this.reapplyAfterReset = Duration.zero,
  });

  /// Whether a paused holder keeps the platform's sound.
  final bool holdsWhilePaused;

  /// How long the sound is kept after the last playing holder.
  final Duration releaseAfterPlayback;

  /// How long the sound is kept after a recording or a call was the last.
  final Duration releaseAfterCapture;

  /// What the platform returns to.
  final SoundResting resting;

  /// How long after a lost sound service came back everything is set up
  /// again.
  final Duration reapplyAfterReset;

  /// A copy with the given values replaced.
  SoundHoldingPolicy copyWith({
    bool? holdsWhilePaused,
    Duration? releaseAfterPlayback,
    Duration? releaseAfterCapture,
    SoundResting? resting,
    Duration? reapplyAfterReset,
  }) => SoundHoldingPolicy(
    holdsWhilePaused: holdsWhilePaused ?? this.holdsWhilePaused,
    releaseAfterPlayback: releaseAfterPlayback ?? this.releaseAfterPlayback,
    releaseAfterCapture: releaseAfterCapture ?? this.releaseAfterCapture,
    resting: resting ?? this.resting,
    reapplyAfterReset: reapplyAfterReset ?? this.reapplyAfterReset,
  );
}
