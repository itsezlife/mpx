import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_pattern.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// A [HapticPlayer] that writes down what it was asked for.
final class FakeHapticPlayer implements HapticPlayer {
  /// Creates the player. [patternSupport] is what it makes of a pattern.
  FakeHapticPlayer({this.patternSupport = HapticPatternSupport.timed});

  /// Every kind played, oldest first.
  final List<HapticKind> played = [];

  /// Every pattern played that is something to feel, oldest first.
  final List<HapticPattern> playedPatterns = [];

  /// Every kind announced, oldest first.
  final List<HapticKind> prepared = [];

  @override
  void prepare(HapticKind kind) => prepared.add(kind);

  @override
  void play(HapticKind kind) => played.add(kind);

  @override
  void playPattern(HapticPattern pattern) {
    if (pattern.steps.isEmpty) return;
    switch (patternSupport) {
      case HapticPatternSupport.timed:
        playedPatterns.add(pattern);
      case HapticPatternSupport.nearest:
        play(pattern.nearest);
      case HapticPatternSupport.none:
        break;
    }
  }

  @override
  final HapticPatternSupport patternSupport;
}
