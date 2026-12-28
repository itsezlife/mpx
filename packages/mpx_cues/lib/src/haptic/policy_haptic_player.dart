import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_pattern.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';
import 'package:mpx_cues/src/haptic/haptic_policy.dart';

/// A [HapticPlayer] that plays through another one where a [HapticPolicy] lets
/// it. It asks the [SoundArbiter] whether the microphone records and files no
/// claim.
final class PolicyHapticPlayer implements HapticPlayer {
  /// Creates a player over [player].
  const PolicyHapticPlayer({
    required SoundArbiter arbiter,
    required HapticPlayer player,
    required HapticPolicy policy,
  }) : _arbiter = arbiter,
       _player = player,
       _policy = policy;

  final SoundArbiter _arbiter;
  final HapticPlayer _player;
  final HapticPolicy _policy;

  bool get _isStill =>
      _policy.isStillWhileRecording && _arbiter.microphoneRecords;

  @override
  void prepare(HapticKind kind) {
    if (!_isStill) _player.prepare(kind);
  }

  @override
  void play(HapticKind kind) {
    if (!_isStill) _player.play(kind);
  }

  @override
  void playPattern(HapticPattern pattern) {
    if (!_isStill) _player.playPattern(pattern);
  }

  @override
  HapticPatternSupport get patternSupport => _player.patternSupport;
}
