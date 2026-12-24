import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust_slider.dart';

/// What the colour controls are at.
@immutable
final class AdjustState {
  /// Creates the state.
  const AdjustState({
    required this.part,
    required this.phase,
    required this.tints,
    required this.section,
    this.blur,
    this.channel = CurveChannel.all,
    this.hasFace = false,
    this.readout,
    this.overlaysHidden = false,
  });

  /// The colour changes as the recipe keeps them, or null when there are
  /// none. During a drag they are already the slider's.
  final AdjustPart? part;

  /// What is going on.
  final AdjustPhase phase;

  /// The picked tints, also one whose intensity is at 0, which [part] leaves
  /// out: its colour stays picked.
  final Map<AdjustTintRange, AdjustTint> tints;

  /// The picked blur, also one whose intensity is at 0; null when none is.
  final RegionalBlur? blur;

  /// The open section: what a finger on the picture works on.
  final AdjustSection section;

  /// The open tone curve.
  final CurveChannel channel;

  /// Whether the picture shows a face, as far as is known.
  final bool hasFace;

  /// The slider whose number stands in place of its name now; null for none.
  final AdjustSlider? readout;

  /// Whether what lies over the picture is out of sight, for a clear view of
  /// what the slider does.
  final bool overlaysHidden;

  /// The colour changes to draw: [part], or null while it is compared with
  /// the picture before them.
  AdjustPart? get shown => phase is AdjustPhase$Comparing ? null : part;

  /// Whether nothing is held. Finishing waits for it.
  bool get isReady => phase is AdjustPhase$Idle;

  /// The value of [slider].
  double valueOf(AdjustSlider slider) => switch (slider) {
    AdjustSlider$Tool(:final tool) => part?.valueOf(tool) ?? 0,
    AdjustSlider$Tint(:final range) => tints[range]?.intensity ?? 0,
    AdjustSlider$Blur() => blur?.intensity ?? 0,
  };

  @override
  bool operator ==(Object other) =>
      other is AdjustState &&
      other.part == part &&
      other.phase == phase &&
      mapEquals(other.tints, tints) &&
      other.blur == blur &&
      other.section == section &&
      other.channel == channel &&
      other.hasFace == hasFace &&
      other.readout == readout &&
      other.overlaysHidden == overlaysHidden;

  @override
  int get hashCode => Object.hash(
    part,
    phase,
    Object.hashAll([for (final range in AdjustTintRange.values) tints[range]]),
    blur,
    section,
    channel,
    hasFace,
    readout,
    overlaysHidden,
  );

  @override
  String toString() => 'AdjustState($phase, $part, readout: $readout)';
}

/// What goes on in the colour controls.
@immutable
sealed class AdjustPhase {
  const AdjustPhase();
}

/// Nothing: every command is taken.
final class AdjustPhase$Idle extends AdjustPhase {
  /// Creates the phase.
  const AdjustPhase$Idle();

  @override
  bool operator ==(Object other) => other is AdjustPhase$Idle;

  @override
  int get hashCode => (AdjustPhase$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// The user holds a slider.
final class AdjustPhase$Sliding extends AdjustPhase {
  /// Creates the phase.
  const AdjustPhase$Sliding(this.slider);

  /// The held slider.
  final AdjustSlider slider;

  @override
  bool operator ==(Object other) =>
      other is AdjustPhase$Sliding && other.slider == slider;

  @override
  int get hashCode => Object.hash(AdjustPhase$Sliding, slider);

  @override
  String toString() => 'sliding($slider)';
}

/// The user holds the picture and sees it without the colour changes.
final class AdjustPhase$Comparing extends AdjustPhase {
  /// Creates the phase.
  const AdjustPhase$Comparing();

  @override
  bool operator ==(Object other) => other is AdjustPhase$Comparing;

  @override
  int get hashCode => (AdjustPhase$Comparing).hashCode;

  @override
  String toString() => 'comparing';
}

/// A part of the regional blur a finger can hold on the picture.
enum AdjustBlurHandle {
  /// Its centre.
  center,

  /// The line where the blur begins.
  falloff,

  /// The line where the blur is whole; or both lines, under two fingers.
  size,

  /// The direction of a band.
  angle,
}

/// The user holds the regional blur on the picture.
final class AdjustPhase$Blurring extends AdjustPhase {
  /// Creates the phase.
  const AdjustPhase$Blurring(this.handle);

  /// What is held.
  final AdjustBlurHandle handle;

  @override
  bool operator ==(Object other) =>
      other is AdjustPhase$Blurring && other.handle == handle;

  @override
  int get hashCode => Object.hash(AdjustPhase$Blurring, handle);

  @override
  String toString() => 'blurring(${handle.name})';
}

/// The user moves a tone of a curve on the picture.
final class AdjustPhase$Curving extends AdjustPhase {
  /// Creates the phase.
  const AdjustPhase$Curving(this.channel, this.level);

  /// The curve.
  final CurveChannel channel;

  /// The held tone.
  final ToneLevel level;

  @override
  bool operator ==(Object other) =>
      other is AdjustPhase$Curving &&
      other.channel == channel &&
      other.level == level;

  @override
  int get hashCode => Object.hash(AdjustPhase$Curving, channel, level);

  @override
  String toString() => 'curving(${channel.name}, ${level.name})';
}

/// Something the colour controls tell once, unlike the states they pass
/// through.
@immutable
sealed class AdjustEvent {
  const AdjustEvent();
}

/// A drag or a command ended with other colours: one step of a history.
final class AdjustEvent$Step extends AdjustEvent {
  /// Creates the event.
  const AdjustEvent$Step(this.part);

  /// The new colour changes; null when there are none.
  final AdjustPart? part;

  @override
  bool operator ==(Object other) =>
      other is AdjustEvent$Step && other.part == part;

  @override
  int get hashCode => Object.hash(AdjustEvent$Step, part);

  @override
  String toString() => 'AdjustEvent.step($part)';
}

/// A slider under a finger came to 0 or to an end: a moment for a haptic.
final class AdjustEvent$Notch extends AdjustEvent {
  /// Creates the event.
  const AdjustEvent$Notch({required this.isEnd});

  /// Whether it is an end of the slider.
  final bool isEnd;

  @override
  bool operator ==(Object other) =>
      other is AdjustEvent$Notch && other.isEnd == isEnd;

  @override
  int get hashCode => Object.hash(AdjustEvent$Notch, isEnd);

  @override
  String toString() => 'AdjustEvent.notch(isEnd: $isEnd)';
}
