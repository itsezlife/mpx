import 'dart:async';

import 'package:meta/meta.dart';
import 'package:mpx_cues/src/apple/apple_cue_channel.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// A touch one of the system's generators on iOS makes.
enum AppleHaptic {
  /// A selection that changed.
  selection,

  /// A light impact.
  light,

  /// A medium impact.
  medium,

  /// A heavy impact.
  heavy,

  /// A soft impact.
  soft,

  /// A rigid impact.
  rigid,

  /// A task that succeeded.
  success,

  /// A task with a warning.
  warning,

  /// A task that failed.
  error,
}

/// One touch of the figure a haptic is made of.
@immutable
final class AppleHapticTouch {
  /// Creates a touch.
  const AppleHapticTouch(
    this.haptic, {
    this.intensity = 1,
    this.after = Duration.zero,
  }) : assert(intensity >= 0 && intensity <= 1, 'a share of the full strength');

  /// The generator.
  final AppleHaptic haptic;

  /// How strong it is, from 0 to 1. The impacts have it; the others are as the
  /// system makes them.
  final double intensity;

  /// How long after the figure began.
  final Duration after;

  Map<String, Object> _toArguments() => {
    'touch': haptic.name,
    'intensity': intensity,
    'after': after.inMicroseconds,
  };
}

/// The [HapticPlayer] of iOS, over the system's own generators, so a kind
/// feels like the rest of the phone. It obeys the user's haptics setting.
///
/// The system lets no haptic through while the app's audio session records,
/// unless the session allows it.
final class AppleHapticPlayer implements HapticPlayer {
  /// Creates the player. [figureOf] gives the figure of each kind,
  /// [standardFigureOf] when not given.
  AppleHapticPlayer({
    List<AppleHapticTouch> Function(HapticKind kind) figureOf =
        standardFigureOf,
  }) : _figureOf = figureOf;

  final List<AppleHapticTouch> Function(HapticKind kind) _figureOf;

  /// The figure of [kind] unless a host gives another: the generator made for
  /// it. The system has none for [HapticKind.notification], which is a soft
  /// touch that leads into a light one.
  static List<AppleHapticTouch> standardFigureOf(HapticKind kind) =>
      switch (kind) {
        HapticKind.selection => const [AppleHapticTouch(AppleHaptic.selection)],
        HapticKind.light => const [AppleHapticTouch(AppleHaptic.light)],
        HapticKind.medium ||
        HapticKind.longPress => const [AppleHapticTouch(AppleHaptic.medium)],
        HapticKind.heavy => const [AppleHapticTouch(AppleHaptic.heavy)],
        HapticKind.soft => const [AppleHapticTouch(AppleHaptic.soft)],
        HapticKind.rigid => const [AppleHapticTouch(AppleHaptic.rigid)],
        HapticKind.success => const [AppleHapticTouch(AppleHaptic.success)],
        HapticKind.warning => const [AppleHapticTouch(AppleHaptic.warning)],
        HapticKind.error => const [AppleHapticTouch(AppleHaptic.error)],
        HapticKind.notification => const [
          AppleHapticTouch(AppleHaptic.soft, intensity: 0.6),
          AppleHapticTouch(
            AppleHaptic.light,
            intensity: 0.6,
            after: Duration(milliseconds: 80),
          ),
        ],
      };

  @override
  void prepare(HapticKind kind) => unawaited(
    AppleCueChannel.call<void>('prepareHaptic', [
      ...{for (final touch in _figureOf(kind)) touch.haptic.name},
    ]),
  );

  @override
  void play(HapticKind kind) => unawaited(
    AppleCueChannel.call<void>('haptic', [
      for (final touch in _figureOf(kind)) touch._toArguments(),
    ]),
  );
}
