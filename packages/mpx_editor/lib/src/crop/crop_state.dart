import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop_policy.dart';
import 'package:mpx_editor/src/crop/crop_scene.dart';

/// What the crop is at, for the controls around it: it changes with what the
/// user did, not with every frame of a movement ([CropScene] does).
@immutable
final class CropState {
  /// Creates the state.
  const CropState({
    required this.geometry,
    required this.phase,
    required this.angle,
    required this.ratio,
    required this.reset,
  });

  /// The crop as the recipe keeps it, or null when the picture is whole and
  /// upright. It always covers its rectangle, also while a gesture has pulled
  /// the picture off the frame; during a movement it is already the end.
  final GeometryPart? geometry;

  /// What is going on.
  final CropPhase phase;

  /// The wheel's angle.
  final EditAngle angle;

  /// The ratio the user locked, as it stands on screen; null when free or
  /// fixed by the scenario.
  final EditRatio? ratio;

  /// What the reset control offers.
  final CropReset reset;

  /// Whether nothing is moving. Finishing waits for it.
  bool get isReady => phase is CropPhase$Idle;

  @override
  bool operator ==(Object other) =>
      other is CropState &&
      other.geometry == geometry &&
      other.phase == phase &&
      other.angle == angle &&
      other.ratio == ratio &&
      other.reset == reset;

  @override
  int get hashCode => Object.hash(geometry, phase, angle, ratio, reset);

  @override
  String toString() =>
      'CropState($phase, $geometry, ${angle.degrees}°, ratio: $ratio, '
      'reset: ${reset.name})';
}

/// What goes on in the crop.
@immutable
sealed class CropPhase {
  const CropPhase();
}

/// Nothing: every command is taken.
final class CropPhase$Idle extends CropPhase {
  /// Creates the phase.
  const CropPhase$Idle();

  @override
  bool operator ==(Object other) => other is CropPhase$Idle;

  @override
  int get hashCode => (CropPhase$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// The user pans or zooms.
final class CropPhase$Moving extends CropPhase {
  /// Creates the phase.
  const CropPhase$Moving();

  @override
  bool operator ==(Object other) => other is CropPhase$Moving;

  @override
  int get hashCode => (CropPhase$Moving).hashCode;

  @override
  String toString() => 'moving';
}

/// The user holds a handle.
final class CropPhase$Resizing extends CropPhase {
  /// Creates the phase.
  const CropPhase$Resizing(this.handle);

  /// The held handle.
  final CropHandle handle;

  @override
  bool operator ==(Object other) =>
      other is CropPhase$Resizing && other.handle == handle;

  @override
  int get hashCode => Object.hash(CropPhase$Resizing, handle);

  @override
  String toString() => 'resizing(${handle.name})';
}

/// The user turns the wheel.
final class CropPhase$Turning extends CropPhase {
  /// Creates the phase.
  const CropPhase$Turning();

  @override
  bool operator ==(Object other) => other is CropPhase$Turning;

  @override
  int get hashCode => (CropPhase$Turning).hashCode;

  @override
  String toString() => 'turning';
}

/// The crop moves by itself; input is ignored until it is there.
final class CropPhase$Settling extends CropPhase {
  /// Creates the phase.
  const CropPhase$Settling(this.settle);

  /// What it does.
  final CropSettle settle;

  @override
  bool operator ==(Object other) =>
      other is CropPhase$Settling && other.settle == settle;

  @override
  int get hashCode => Object.hash(CropPhase$Settling, settle);

  @override
  String toString() => 'settling(${settle.name})';
}

/// The movements the crop makes by itself.
enum CropSettle {
  /// The picture returns over the whole frame.
  fitBack,

  /// The frame returns to its place, the picture with it.
  fill,

  /// A quarter turn, with the way back to the whole picture before it.
  turn,

  /// A flip.
  mirror,

  /// The way to a picked ratio.
  ratio,

  /// A reset, or the suggested angle.
  reset,
}

/// Something the crop tells once, unlike the states it passes through.
@immutable
sealed class CropEvent {
  const CropEvent();
}

/// A gesture or a command ended with another crop: one step of a history.
/// [geometry] is final, though the crop may still move to it on screen.
final class CropEvent$Step extends CropEvent {
  /// Creates the event.
  const CropEvent$Step(this.geometry);

  /// The new crop; null when the picture is whole and upright again.
  final GeometryPart? geometry;

  @override
  bool operator ==(Object other) =>
      other is CropEvent$Step && other.geometry == geometry;

  @override
  int get hashCode => Object.hash(CropEvent$Step, geometry);

  @override
  String toString() => 'CropEvent.step($geometry)';
}

/// The wheel passed a notch, or reached an end of its range: a moment for a
/// haptic.
final class CropEvent$Notch extends CropEvent {
  /// Creates the event.
  const CropEvent$Notch({required this.isEnd});

  /// Whether it is an end of the range.
  final bool isEnd;

  @override
  bool operator ==(Object other) =>
      other is CropEvent$Notch && other.isEnd == isEnd;

  @override
  int get hashCode => Object.hash(CropEvent$Notch, isEnd);

  @override
  String toString() => 'CropEvent.notch(isEnd: $isEnd)';
}
