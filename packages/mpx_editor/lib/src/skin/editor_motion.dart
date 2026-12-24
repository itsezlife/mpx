import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// The durations and curves of the editor's look.
///
/// Entering a tool is two movements, one after the other: the host's bars
/// leave ([bars]), then the picture moves into the tool's frame ([picture]).
/// Leaving is the same in reverse. A tool cannot be switched while either
/// runs.
@immutable
final class EditorMotion {
  /// Creates the motion; the defaults are the preset look.
  const EditorMotion({
    this.bars = const Duration(milliseconds: 200),
    this.picture = const Duration(milliseconds: 200),
    this.curve = Curves.easeInOutSine,
    this.reset = const Duration(milliseconds: 150),
    this.resetCurve = Curves.ease,
    this.readout = const Duration(milliseconds: 250),
    this.readoutCurve = Curves.decelerate,
    this.choice = const Duration(milliseconds: 200),
    this.videoStage = const Duration(milliseconds: 200),
    this.loopTurn = const Duration(milliseconds: 200),
    this.stripFrame = const Duration(milliseconds: 350),
  });

  /// How long the bars take to come or go.
  final Duration bars;

  /// How long the picture takes to reach its new frame.
  final Duration picture;

  /// The curve of both.
  final Curve curve;

  /// How long the button that resets a tool takes to come or go.
  final Duration reset;

  /// The curve of [reset].
  final Curve resetCurve;

  /// How long a slider's number takes to stand in place of its name, and the
  /// name to come back.
  final Duration readout;

  /// The curve of [readout].
  final Curve readoutCurve;

  /// How long a round choice takes to fill or to empty.
  final Duration choice;

  /// How long a video's timeline takes to go, and then what takes its place to
  /// come: the quality steps, the choice of a cover.
  final Duration videoStage;

  /// How long the play handle shrinks at the end of a loop while it grows at
  /// the start.
  final Duration loopTurn;

  /// How long a frame of a video's strip takes to fade in.
  final Duration stripFrame;

  /// The whole of entering or leaving a tool.
  Duration get modeSwitch => bars + picture;
}
