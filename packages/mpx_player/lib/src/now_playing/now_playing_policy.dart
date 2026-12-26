import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';

/// What of a shared player the system's controls show and offer, and what stays
/// awake for it.
///
/// The presets are plain values; replace a part with [copyWith], or write
/// another.
@immutable
final class NowPlayingPolicy {
  /// Creates a policy; the default shows nothing.
  const NowPlayingPolicy({
    this.controls = const {},
    this.stepsNeedNeighbour = false,
    this.skipBy = const Duration(seconds: 15),
    this.speeds = const [1, 1.5, 2],
    this.hidesWhenLocked = false,
    this.keepsAppAwake = const {},
    this.keepsScreenOn = const {},
  });

  /// The preset of [platform], or of a browser when [isWeb].
  factory NowPlayingPolicy.of(TargetPlatform platform, {bool isWeb = kIsWeb}) =>
      const NowPlayingPolicy();

  /// The kinds that are shown, and what each offers. A kind that is not here is
  /// not shown.
  final Map<SoundKind, Set<NowPlayingControl>> controls;

  /// Whether next and previous are offered only while the queue has an item
  /// there.
  final bool stepsNeedNeighbour;

  /// How far a skip goes where the system does not say.
  final Duration skipBy;

  /// The speeds to choose from, for kinds that offer
  /// [NowPlayingControl.speed].
  final List<double> speeds;

  /// Whether nothing is shown while the app is locked.
  final bool hidesWhenLocked;

  /// The kinds that keep the app awake while they play.
  final Set<SoundKind> keepsAppAwake;

  /// The kinds that keep the screen on while they play.
  final Set<SoundKind> keepsScreenOn;
}
