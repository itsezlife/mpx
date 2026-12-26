import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/android/android_haptic_player.dart';
import 'package:mpx_cues/src/apple/apple_haptic_player.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';
import 'package:mpx_cues/src/haptic/haptic_policy.dart';
import 'package:mpx_cues/src/haptic/policy_haptic_player.dart';

/// The [HapticPlayer] of the platform the app runs on.
abstract final class PlatformHapticPlayer {
  /// The player of this platform. The desktop and the web have no haptics:
  /// theirs does nothing.
  ///
  /// With the app's [arbiter] it follows the platform's [HapticPolicy], as on
  /// iOS, where nothing trembles while the microphone records. A host that
  /// wants another policy creates a [PolicyHapticPlayer] itself.
  static HapticPlayer forPlatform({SoundArbiter? arbiter}) =>
      switch (defaultTargetPlatform) {
        _ when kIsWeb => const NoHapticPlayer(),
        TargetPlatform.windows ||
        TargetPlatform.linux ||
        TargetPlatform.macOS ||
        TargetPlatform.fuchsia => const NoHapticPlayer(),
        TargetPlatform.iOS => _under(
          arbiter,
          HapticPolicies.ios,
          AppleHapticPlayer(),
        ),
        TargetPlatform.android => _under(
          arbiter,
          HapticPolicies.android,
          AndroidHapticPlayer(),
        ),
      };

  static HapticPlayer _under(
    SoundArbiter? arbiter,
    HapticPolicy policy,
    HapticPlayer player,
  ) => arbiter == null
      ? player
      : PolicyHapticPlayer(arbiter: arbiter, player: player, policy: policy);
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
