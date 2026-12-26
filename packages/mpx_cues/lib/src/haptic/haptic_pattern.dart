import 'package:flutter/foundation.dart';
import 'package:mpx_cues/src/haptic/haptic_kind.dart';

/// A stretch of a [HapticPattern]: the motor on, or still.
@immutable
final class HapticSegment {
  /// The motor on for [length], at [strength].
  const HapticSegment.on(this.length, {this.strength})
    : assert(
        strength == null || (strength > 0 && strength <= 1),
        'a share of the full strength',
      ),
      isOn = true;

  /// Stillness for [length].
  const HapticSegment.off(this.length) : isOn = false, strength = null;

  const HapticSegment._(this.length, {required this.isOn, this.strength});

  /// How long it is.
  final Duration length;

  /// Whether the motor is on.
  final bool isOn;

  /// How strong it is, up to 1; null for the device's usual strength. A device
  /// without strengths is on or still.
  final double? strength;

  bool _isLike(HapticSegment other) =>
      other.isOn == isOn && other.strength == strength;

  HapticSegment _joined(HapticSegment next) =>
      HapticSegment._(length + next.length, isOn: isOn, strength: strength);

  @override
  bool operator ==(Object other) =>
      other is HapticSegment &&
      other.length == length &&
      other.isOn == isOn &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(length, isOn, strength);

  @override
  String toString() => switch (strength) {
    _ when !isOn => 'off ${length.inMilliseconds} ms',
    null => 'on ${length.inMilliseconds} ms',
    final strength => 'on ${length.inMilliseconds} ms at $strength',
  };
}

/// A vibration of its own, played once: for what no [HapticKind] says, as a
/// notice the user gave a rhythm of its own.
@immutable
final class HapticPattern {
  /// The [segments] in turn, and the kind [nearest] to them.
  const HapticPattern(this.segments, {required this.nearest});

  /// A pattern of [lengths] that wait and vibrate in turn, a wait first.
  factory HapticPattern.alternating(
    List<Duration> lengths, {
    required HapticKind nearest,
  }) => HapticPattern([
    for (final (i, length) in lengths.indexed)
      i.isEven ? HapticSegment.off(length) : HapticSegment.on(length),
  ], nearest: nearest);

  /// What it is made of.
  final List<HapticSegment> segments;

  /// What is felt instead on a platform that takes no patterns.
  final HapticKind nearest;

  /// The [segments] as a motor takes them: none without a length, neighbours
  /// that are alike joined, no stillness at the end. Empty for a pattern that
  /// is never on, which is nothing to feel.
  List<HapticSegment> get steps {
    final steps = <HapticSegment>[];
    for (final segment in segments) {
      if (segment.length <= Duration.zero) continue;
      final last = steps.lastOrNull;
      if (last == null || !last._isLike(segment)) {
        steps.add(segment);
      } else {
        steps.last = last._joined(segment);
      }
    }
    if (steps.lastOrNull case HapticSegment(isOn: false)) steps.removeLast();
    return steps;
  }

  @override
  bool operator ==(Object other) =>
      other is HapticPattern &&
      other.nearest == nearest &&
      listEquals(other.segments, segments);

  @override
  int get hashCode => Object.hash(nearest, Object.hashAll(segments));

  @override
  String toString() => 'HapticPattern(${segments.join(', ')}; $nearest)';
}
