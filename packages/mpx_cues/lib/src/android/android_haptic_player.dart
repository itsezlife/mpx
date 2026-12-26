import 'dart:async';

import 'package:mpx_cues/src/android/android_haptic_figure.dart';
import 'package:mpx_cues/src/channel/cue_channel.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';
import 'package:mpx_cues/src/haptic/haptic_pattern.dart';
import 'package:mpx_cues/src/haptic/haptic_player.dart';

/// The [HapticPlayer] of Android, over the device's motor.
///
/// It plays as touch feedback, so nothing trembles where the user turned that
/// off. A new haptic ends the one before.
final class AndroidHapticPlayer implements HapticPlayer {
  /// Creates the player. [figureOf] gives the figure of each kind,
  /// [standardFigureOf] when not given. No tier better than [highest] is used,
  /// which is how a lower one is felt on a device that has them all; it is of
  /// the kinds only.
  ///
  /// [waveformOf] gives the waveform of a pattern, [standardWaveformOf] when
  /// not given. Its strengths count where the motor has them (Android 8 on);
  /// elsewhere it is on or still.
  AndroidHapticPlayer({
    AndroidHapticFigure Function(HapticKind kind) figureOf = standardFigureOf,
    AndroidHapticTier highest = AndroidHapticTier.primitives,
    List<AndroidHapticStep> Function(HapticPattern pattern) waveformOf =
        standardWaveformOf,
  }) : _figureOf = figureOf,
       _highest = highest,
       _waveformOf = waveformOf;

  final AndroidHapticFigure Function(HapticKind kind) _figureOf;
  final AndroidHapticTier _highest;
  final List<AndroidHapticStep> Function(HapticPattern pattern) _waveformOf;

  /// The waveform of [pattern] unless a host gives another: its own steps, no
  /// shorter than the millisecond the motor counts in.
  static List<AndroidHapticStep> standardWaveformOf(HapticPattern pattern) => [
    for (final HapticSegment(:length, :isOn, :strength) in pattern.steps)
      switch (length < _shortest ? _shortest : length) {
        final length when !isOn => AndroidHapticStep.pause(length),
        final length when strength == null => AndroidHapticStep.usual(length),
        final length => AndroidHapticStep(
          length,
          amplitude: (strength * 255).round().clamp(1, 255),
        ),
      },
  ];

  static const Duration _shortest = Duration(milliseconds: 1);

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

  @override
  void playPattern(HapticPattern pattern) {
    if (pattern.steps.isEmpty) return;
    final waveform = _waveformOf(pattern);
    if (waveform.isEmpty) return;
    unawaited(
      CueChannel.call<void>('hapticPattern', {
        'timings': [for (final step in waveform) step.length.inMilliseconds],
        'amplitudes': [for (final step in waveform) step.amplitude],
      }),
    );
  }

  @override
  HapticPatternSupport get patternSupport => HapticPatternSupport.timed;
}
