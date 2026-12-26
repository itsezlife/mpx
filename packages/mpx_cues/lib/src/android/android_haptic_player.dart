import 'dart:async';

import 'package:mpx_cues/src/android/android_haptic_figure.dart';
import 'package:mpx_cues/src/channel/cue_channel.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// The [HapticPlayer] of Android, over the device's motor.
///
/// It plays as touch feedback, so nothing trembles where the user turned that
/// off. A new haptic ends the one before.
final class AndroidHapticPlayer implements HapticPlayer {
  /// Creates the player. [figureOf] gives the figure of each kind,
  /// [standardFigureOf] when not given. No tier better than [highest] is used,
  /// which is how a lower one is felt on a device that has them all.
  AndroidHapticPlayer({
    AndroidHapticFigure Function(HapticKind kind) figureOf = standardFigureOf,
    AndroidHapticTier highest = AndroidHapticTier.primitives,
  }) : _figureOf = figureOf,
       _highest = highest;

  final AndroidHapticFigure Function(HapticKind kind) _figureOf;
  final AndroidHapticTier _highest;

  /// The figure of [kind] unless a host gives another.
  static AndroidHapticFigure standardFigureOf(
    HapticKind kind,
  ) => switch (kind) {
    HapticKind.selection => const AndroidHapticFigure(
      primitives: [AndroidHapticTouch(AndroidHapticPrimitive.tick, scale: 0.5)],
      predefined: AndroidHapticEffect.tick,
      waveform: [AndroidHapticStep(Duration(milliseconds: 1), amplitude: 65)],
    ),
    HapticKind.light => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.click, scale: 0.35),
      ],
      predefined: AndroidHapticEffect.click,
      waveform: [AndroidHapticStep(Duration(milliseconds: 7), amplitude: 65)],
    ),
    HapticKind.medium => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.click, scale: 0.7),
      ],
      predefined: AndroidHapticEffect.click,
      waveform: [AndroidHapticStep(Duration(milliseconds: 7), amplitude: 145)],
      pulse: Duration(milliseconds: 70),
    ),
    HapticKind.heavy => const AndroidHapticFigure(
      primitives: [AndroidHapticTouch(AndroidHapticPrimitive.click)],
      predefined: AndroidHapticEffect.heavyClick,
      waveform: [AndroidHapticStep(Duration(milliseconds: 7))],
      pulse: Duration(milliseconds: 80),
    ),
    HapticKind.soft => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.lowTick, scale: 0.7),
      ],
      predefined: AndroidHapticEffect.tick,
      waveform: [AndroidHapticStep(Duration(milliseconds: 10), amplitude: 175)],
      pulse: Duration(milliseconds: 55),
    ),
    HapticKind.rigid => const AndroidHapticFigure(
      primitives: [AndroidHapticTouch(AndroidHapticPrimitive.tick, scale: 0.9)],
      predefined: AndroidHapticEffect.click,
      waveform: [AndroidHapticStep(Duration(milliseconds: 3), amplitude: 225)],
      pulse: Duration(milliseconds: 50),
    ),
    HapticKind.success => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.click, scale: 0.7),
        AndroidHapticTouch(
          AndroidHapticPrimitive.click,
          after: Duration(milliseconds: 65),
        ),
      ],
      predefined: AndroidHapticEffect.doubleClick,
      waveform: [
        AndroidHapticStep(Duration(milliseconds: 14), amplitude: 175),
        AndroidHapticStep.pause(Duration(milliseconds: 65)),
        AndroidHapticStep(Duration(milliseconds: 14)),
      ],
      pulse: Duration(milliseconds: 65),
    ),
    HapticKind.warning => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.click, scale: 0.9),
        AndroidHapticTouch(
          AndroidHapticPrimitive.click,
          scale: 0.7,
          after: Duration(milliseconds: 65),
        ),
      ],
      predefined: AndroidHapticEffect.doubleClick,
      waveform: [
        AndroidHapticStep(Duration(milliseconds: 14), amplitude: 225),
        AndroidHapticStep.pause(Duration(milliseconds: 64)),
        AndroidHapticStep(Duration(milliseconds: 14), amplitude: 175),
      ],
      pulse: Duration(milliseconds: 65),
    ),
    HapticKind.error => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.click, scale: 0.8),
        AndroidHapticTouch(
          AndroidHapticPrimitive.click,
          scale: 0.8,
          after: Duration(milliseconds: 50),
        ),
        AndroidHapticTouch(
          AndroidHapticPrimitive.click,
          after: Duration(milliseconds: 50),
        ),
        AndroidHapticTouch(
          AndroidHapticPrimitive.click,
          scale: 0.55,
          after: Duration(milliseconds: 50),
        ),
      ],
      predefined: AndroidHapticEffect.heavyClick,
      waveform: [
        AndroidHapticStep(Duration(milliseconds: 14), amplitude: 200),
        AndroidHapticStep.pause(Duration(milliseconds: 48)),
        AndroidHapticStep(Duration(milliseconds: 14), amplitude: 200),
        AndroidHapticStep.pause(Duration(milliseconds: 48)),
        AndroidHapticStep(Duration(milliseconds: 14)),
        AndroidHapticStep.pause(Duration(milliseconds: 48)),
        AndroidHapticStep(Duration(milliseconds: 20), amplitude: 145),
      ],
      pulse: Duration(milliseconds: 65),
    ),
    HapticKind.notification => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.quickRise, scale: 0.6),
        AndroidHapticTouch(
          AndroidHapticPrimitive.click,
          scale: 0.6,
          after: Duration(milliseconds: 30),
        ),
      ],
      predefined: AndroidHapticEffect.click,
      waveform: [AndroidHapticStep(Duration(milliseconds: 20), amplitude: 145)],
      pulse: Duration(milliseconds: 50),
    ),
    HapticKind.longPress => const AndroidHapticFigure(
      primitives: [
        AndroidHapticTouch(AndroidHapticPrimitive.click, scale: 0.8),
      ],
      predefined: AndroidHapticEffect.heavyClick,
      waveform: [AndroidHapticStep(Duration(milliseconds: 20), amplitude: 200)],
      pulse: Duration(milliseconds: 70),
    ),
  };

  /// Nothing: the motor needs no warning.
  @override
  void prepare(HapticKind kind) {}

  @override
  void play(HapticKind kind) {
    final figure = _figureOf(kind);
    unawaited(
      CueChannel.call<void>('haptic', {
        'highest': _highest.name,
        'primitives': [
          for (final touch in figure.primitives)
            {
              'primitive': touch.primitive.name,
              'scale': touch.scale,
              'after': touch.after.inMilliseconds,
            },
        ],
        'predefined': figure.predefined?.name,
        'timings': [
          for (final step in figure.waveform) step.length.inMilliseconds,
        ],
        'amplitudes': [for (final step in figure.waveform) step.amplitude],
        'pulse': figure.pulse.inMilliseconds,
      }),
    );
  }
}
