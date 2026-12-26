import 'package:flutter/foundation.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// The [HapticPlayer] of the platform the app runs on.
abstract final class PlatformHapticPlayer {
  /// The player of this platform, or null where there is none yet. Windows,
  /// Linux and the web have no haptics: theirs does nothing.
  static HapticPlayer? forPlatform() => switch (defaultTargetPlatform) {
    _ when kIsWeb => const NoHapticPlayer(),
    TargetPlatform.windows ||
    TargetPlatform.linux ||
    TargetPlatform.fuchsia => const NoHapticPlayer(),
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => null,
  };
}

/// The [HapticPlayer] of a platform without haptics.
final class NoHapticPlayer implements HapticPlayer {
  /// Creates the player.
  const NoHapticPlayer();

  @override
  void prepare(HapticKind kind) {}

  @override
  void play(HapticKind kind) {}
}
