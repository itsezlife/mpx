import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';

/// What the paint is at.
@immutable
final class PaintState {
  /// Creates the state.
  const PaintState({
    required this.paint,
    required this.phase,
    required this.brush,
    required this.tools,
    required this.fillsShapes,
    this.shape,
  });

  /// What is painted, as the recipe keeps it, or null when nothing is. A
  /// stroke or a change of a shape in progress is in it.
  final PaintPart? paint;

  /// What is going on.
  final PaintPhase phase;

  /// The brush in hand.
  final PaintBrush brush;

  /// What each brush is set to.
  final Map<PaintBrush, PaintTool> tools;

  /// Whether a new shape is filled.
  final bool fillsShapes;

  /// The shape that is selected, whose handles show; null when a touch draws.
  final PaintShape? shape;

  /// What the [brush] is set to.
  PaintTool get tool => tools[brush]!;

  /// Whether nothing is in progress. Finishing and undoing wait for it.
  bool get isReady => phase is PaintPhase$Idle;

  @override
  bool operator ==(Object other) =>
      other is PaintState &&
      other.paint == paint &&
      other.phase == phase &&
      other.brush == brush &&
      mapEquals(other.tools, tools) &&
      other.fillsShapes == fillsShapes &&
      other.shape == shape;

  @override
  int get hashCode => Object.hash(
    paint,
    phase,
    brush,
    Object.hashAllUnordered(tools.values),
    fillsShapes,
    shape,
  );

  @override
  String toString() => 'PaintState($phase, ${brush.name}, $paint)';
}

/// What goes on in the paint.
@immutable
sealed class PaintPhase {
  const PaintPhase();
}

/// Nothing: every command is taken.
final class PaintPhase$Idle extends PaintPhase {
  /// Creates the phase.
  const PaintPhase$Idle();

  @override
  bool operator ==(Object other) => other is PaintPhase$Idle;

  @override
  int get hashCode => (PaintPhase$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// A pointer is down and draws.
final class PaintPhase$Drawing extends PaintPhase {
  /// Creates the phase.
  const PaintPhase$Drawing();

  @override
  bool operator ==(Object other) => other is PaintPhase$Drawing;

  @override
  int get hashCode => (PaintPhase$Drawing).hashCode;

  @override
  String toString() => 'drawing';
}

/// The selected shape is moved or changed.
final class PaintPhase$Reshaping extends PaintPhase {
  /// Creates the phase.
  const PaintPhase$Reshaping([this.handle]);

  /// The held handle; null when the whole shape is held.
  final PaintHandle? handle;

  @override
  bool operator ==(Object other) =>
      other is PaintPhase$Reshaping && other.handle == handle;

  @override
  int get hashCode => Object.hash(PaintPhase$Reshaping, handle);

  @override
  String toString() => 'reshaping(${handle?.name ?? 'whole'})';
}

/// Something the paint tells once, unlike the states it passes through.
@immutable
sealed class PaintEvent {
  const PaintEvent();
}

/// A gesture or a command ended with another paint: one step of a history.
final class PaintEvent$Step extends PaintEvent {
  /// Creates the event.
  const PaintEvent$Step(this.paint);

  /// The new paint; null when nothing is painted any more.
  final PaintPart? paint;

  @override
  bool operator ==(Object other) =>
      other is PaintEvent$Step && other.paint == paint;

  @override
  int get hashCode => Object.hash(PaintEvent$Step, paint);

  @override
  String toString() => 'PaintEvent.step($paint)';
}

/// A stroke or a shape was refused: the policy's most items are there. A
/// moment for a word to the user.
final class PaintEvent$Full extends PaintEvent {
  /// Creates the event.
  const PaintEvent$Full();

  @override
  bool operator ==(Object other) => other is PaintEvent$Full;

  @override
  int get hashCode => (PaintEvent$Full).hashCode;

  @override
  String toString() => 'PaintEvent.full';
}
