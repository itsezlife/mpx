import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';

/// Whether the surface goes from one tool to another.
enum EditSurfacePhase {
  /// Nothing moves: a tool can be entered or left.
  resting,

  /// What was there goes: the bars around the picture, or the controls of the
  /// tool that is left, the picture coming back from its frame.
  leaving,

  /// What is next comes: the picture goes into the frame of the tool and its
  /// controls come, or the bars come back.
  arriving,
}

/// Which regions the surface shows, for its layout and its skin. What the
/// buttons may do is the session's state.
@immutable
final class EditSurfaceState {
  /// Creates the state.
  const EditSurfaceState({
    this.tool,
    this.isHome = false,
    this.phase = EditSurfacePhase.resting,
  });

  /// The tool whose controls and overlay are there; null outside of the tools.
  ///
  /// While a tool is left it is still that one, though the session is out of
  /// it already.
  final EditTool? tool;

  /// Whether [tool] is the one the surface rests in, with the bars around it
  /// (`EditSurfaceController.home`).
  final bool isHome;

  /// Whether it goes from one tool to another.
  final EditSurfacePhase phase;

  /// The mode of the [tool].
  EditMode? get mode => tool == null ? null : EditMode.of(tool!);

  /// Whether nothing moves.
  bool get isResting => phase == EditSurfacePhase.resting;

  @override
  bool operator ==(Object other) =>
      other is EditSurfaceState &&
      other.tool == tool &&
      other.isHome == isHome &&
      other.phase == phase;

  @override
  int get hashCode => Object.hash(tool, isHome, phase);

  @override
  String toString() =>
      'EditSurfaceState(${tool?.name}${isHome ? ', home' : ''}, ${phase.name})';
}

/// How long the surface takes from one tool to another: two movements, one
/// after the other. Nothing can be entered or left while either runs.
@immutable
final class EditSwitchTiming {
  /// Creates the timing.
  const EditSwitchTiming({
    this.bars = const Duration(milliseconds: 200),
    this.picture = const Duration(milliseconds: 200),
    this.curve = Curves.easeInOutSine,
  });

  /// No movement at all, for a user who asked for less motion.
  static const EditSwitchTiming none = EditSwitchTiming(
    bars: Duration.zero,
    picture: Duration.zero,
  );

  /// The bars around the picture come or go.
  final Duration bars;

  /// The picture goes into a tool's frame or back, and the tool's controls
  /// with it.
  final Duration picture;

  /// The curve of both.
  final Curve curve;

  @override
  bool operator ==(Object other) =>
      other is EditSwitchTiming &&
      other.bars == bars &&
      other.picture == picture &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(bars, picture, curve);
}
