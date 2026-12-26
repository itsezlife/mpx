import 'package:meta/meta.dart';

/// How Android makes a haptic, the best first. A device has a tier when its
/// system and its motor do.
enum AndroidHapticTier {
  /// Tuned touches put together, from Android 11 on.
  primitives,

  /// One of the system's own effects, from Android 10 on.
  predefined,

  /// A pattern of strengths, from Android 8 on with a motor that has them.
  waveform,

  /// The motor on for a while.
  pulse,
}

/// A tuned touch of the device.
enum AndroidHapticPrimitive {
  /// A short, clear touch.
  click,

  /// A deep one that rings out. From Android 12 on.
  thud,

  /// One that turns. From Android 12 on.
  spin,

  /// A quick swell.
  quickRise,

  /// A slow swell.
  slowRise,

  /// A quick fade.
  quickFall,

  /// A light, crisp touch.
  tick,

  /// A light, low one. From Android 12 on.
  lowTick,
}

/// One of the system's own effects.
enum AndroidHapticEffect {
  /// A click.
  click,

  /// Two clicks.
  doubleClick,

  /// A light click.
  tick,

  /// A heavy click.
  heavyClick,
}

/// One primitive of a figure.
@immutable
final class AndroidHapticTouch {
  /// Creates a touch.
  const AndroidHapticTouch(
    this.primitive, {
    this.scale = 1,
    this.after = Duration.zero,
  }) : assert(scale >= 0 && scale <= 1, 'a share of the full strength');

  /// Which.
  final AndroidHapticPrimitive primitive;

  /// How strong it is, from 0 to 1.
  final double scale;

  /// How long after the end of the one before.
  final Duration after;
}

/// A step of a waveform.
@immutable
final class AndroidHapticStep {
  /// Creates a step of [length] at [amplitude], from 1 to 255.
  const AndroidHapticStep(this.length, {this.amplitude = 255})
    : assert(amplitude >= 0 && amplitude <= 255, 'the system counts to 255');

  /// A step of stillness.
  const AndroidHapticStep.pause(this.length) : amplitude = 0;

  /// A step at the strength the device vibrates with by itself.
  const AndroidHapticStep.usual(this.length) : amplitude = -1;

  /// How long it is.
  final Duration length;

  /// How strong it is; -1 for the device's usual strength.
  final int amplitude;
}

/// What a haptic is made of on each tier.
///
/// The device plays the best tier it has that is described here; without any
/// it does nothing.
@immutable
final class AndroidHapticFigure {
  /// Creates a figure.
  const AndroidHapticFigure({
    this.primitives = const [],
    this.predefined,
    this.waveform = const [],
    this.pulse = Duration.zero,
  });

  /// See [AndroidHapticTier.primitives]. The tier counts only where the device
  /// has every one of them.
  final List<AndroidHapticTouch> primitives;

  /// See [AndroidHapticTier.predefined].
  final AndroidHapticEffect? predefined;

  /// See [AndroidHapticTier.waveform].
  final List<AndroidHapticStep> waveform;

  /// See [AndroidHapticTier.pulse]. None by default: better nothing than a
  /// buzz for a light touch.
  final Duration pulse;
}
