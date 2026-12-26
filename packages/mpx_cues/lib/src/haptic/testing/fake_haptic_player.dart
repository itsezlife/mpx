import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// A [HapticPlayer] that writes down what it was asked for.
final class FakeHapticPlayer implements HapticPlayer {
  /// Every kind played, oldest first.
  final List<HapticKind> played = [];

  /// Every kind announced, oldest first.
  final List<HapticKind> prepared = [];

  @override
  void prepare(HapticKind kind) => prepared.add(kind);

  @override
  void play(HapticKind kind) => played.add(kind);
}
