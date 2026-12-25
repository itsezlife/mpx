import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_switch.dart';
import 'package:mpx_editor/src/video/video.dart';

/// The durations and curves of the editor's look.
@immutable
final class EditorMotion {
  /// Creates the motion; the defaults are the preset look.
  const EditorMotion({
    this.opening = const Duration(milliseconds: 200),
    this.backdrop = const Duration(milliseconds: 200),
    this.switching = const EditSwitchTiming(),
    this.overlay = const Duration(milliseconds: 200),
    this.notice = const Duration(milliseconds: 200),
    this.popup = const Duration(milliseconds: 150),
    this.reset = const Duration(milliseconds: 150),
    this.resetCurve = Curves.ease,
    this.readout = const Duration(milliseconds: 250),
    this.readoutCurve = Curves.decelerate,
    this.choice = const Duration(milliseconds: 200),
    this.choiceCurve = Curves.easeInOutSine,
    this.drawRow = const EditorSwitchMotion(
      leaving: EditorSwitchLeg(
        duration: Duration(milliseconds: 45),
        curve: Curves.easeIn,
        shift: 16,
        scale: 0.9,
      ),
      arriving: EditorSwitchLeg(
        duration: Duration(milliseconds: 255),
        // Nothing is there for a moment.
        curve: Interval(0.15, 1, curve: Curves.easeOutExpo),
        shift: -16,
        scale: 0.9,
      ),
    ),
    this.drawTop = const EditorSwitchMotion(
      leaving: EditorSwitchLeg(
        duration: Duration(milliseconds: 90),
        curve: Curves.easeIn,
        shift: -16,
      ),
      arriving: EditorSwitchLeg(
        duration: Duration(milliseconds: 250),
        curve: Curves.easeOutQuint,
        shift: -16,
      ),
    ),
    this.glyph = const EditorSwitchMotion(
      leaving: EditorSwitchLeg(
        duration: Duration(milliseconds: 75),
        scale: 0.5,
        opacity: 1,
      ),
      arriving: EditorSwitchLeg(
        duration: Duration(milliseconds: 75),
        scale: 0.5,
        opacity: 1,
      ),
    ),
    this.videoStage = const EditorSwitchMotion(
      leaving: EditorSwitchLeg(
        duration: Duration(milliseconds: 200),
        curve: Curves.easeIn,
        shift: 24,
      ),
      arriving: EditorSwitchLeg(
        duration: Duration(milliseconds: 200),
        curve: Curves.easeOut,
        shift: 24,
      ),
    ),
    this.loopTurn = const Duration(milliseconds: 200),
    this.stripFrame = const Duration(milliseconds: 350),
    this.cover = const VideoCoverTiming(),
    this.qualityStep = const Duration(milliseconds: 120),
    this.qualityStepCurve = Curves.linear,
  });

  /// The motion in a window.
  static const EditorMotion $Desktop = EditorMotion(
    switching: EditSwitchTiming.$Desktop,
    // As the bars themselves: down out of the plate, the next one up into it.
    drawRow: EditorSwitchMotion(
      leaving: EditorSwitchLeg(
        duration: Duration(milliseconds: 100),
        curve: Curves.easeInCirc,
        shift: 48,
        opacity: 1,
      ),
      arriving: EditorSwitchLeg(
        duration: Duration(milliseconds: 100),
        curve: Curves.easeOutCirc,
        shift: 48,
        opacity: 1,
      ),
    ),
    stripFrame: Duration.zero,
  );

  /// How long a route with the editor takes to come and to go.
  final Duration opening;

  /// How long the backdrop of a window takes to follow the app from a light
  /// theme to a dark one, or back.
  final Duration backdrop;

  /// From one tool to another.
  final EditSwitchTiming switching;

  /// How long what a colour tool has over the picture takes to give way to a
  /// finger, and to be back.
  final Duration overlay;

  /// How long a notice takes to come and to go.
  final Duration notice;

  /// How long a popup that is closed takes to go.
  final Duration popup;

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

  /// The curve of [choice].
  final Curve choiceCurve;

  /// The brushes, the look of a text and the host's content, in the place of
  /// each other in their bar.
  final EditorSwitchMotion drawRow;

  /// Undo and the rest over a drawing, and what ends the typing of a text in
  /// their place.
  final EditorSwitchMotion drawTop;

  /// The sign of a drawing's button that is another one now.
  final EditorSwitchMotion glyph;

  /// A video's timeline, the quality steps and the choice of a cover, in the
  /// place of each other.
  final EditorSwitchMotion videoStage;

  /// How long the play handle shrinks at the end of a loop while it grows at
  /// the start.
  final Duration loopTurn;

  /// How long a frame of a video's strip takes to fade in.
  final Duration stripFrame;

  /// What shows in a window that the play handle chooses the cover.
  final VideoCoverTiming cover;

  /// How long the mark of the chosen quality takes to the next step in a
  /// window.
  final Duration qualityStep;

  /// The curve of [qualityStep].
  final Curve qualityStepCurve;

  /// This motion with the given fields replaced.
  EditorMotion copyWith({
    Duration? opening,
    Duration? backdrop,
    EditSwitchTiming? switching,
    Duration? overlay,
    Duration? notice,
    Duration? popup,
    Duration? reset,
    Curve? resetCurve,
    Duration? readout,
    Curve? readoutCurve,
    Duration? choice,
    Curve? choiceCurve,
    EditorSwitchMotion? drawRow,
    EditorSwitchMotion? drawTop,
    EditorSwitchMotion? glyph,
    EditorSwitchMotion? videoStage,
    Duration? loopTurn,
    Duration? stripFrame,
    VideoCoverTiming? cover,
    Duration? qualityStep,
    Curve? qualityStepCurve,
  }) => EditorMotion(
    opening: opening ?? this.opening,
    backdrop: backdrop ?? this.backdrop,
    switching: switching ?? this.switching,
    overlay: overlay ?? this.overlay,
    notice: notice ?? this.notice,
    popup: popup ?? this.popup,
    reset: reset ?? this.reset,
    resetCurve: resetCurve ?? this.resetCurve,
    readout: readout ?? this.readout,
    readoutCurve: readoutCurve ?? this.readoutCurve,
    choice: choice ?? this.choice,
    choiceCurve: choiceCurve ?? this.choiceCurve,
    drawRow: drawRow ?? this.drawRow,
    drawTop: drawTop ?? this.drawTop,
    glyph: glyph ?? this.glyph,
    videoStage: videoStage ?? this.videoStage,
    loopTurn: loopTurn ?? this.loopTurn,
    stripFrame: stripFrame ?? this.stripFrame,
    cover: cover ?? this.cover,
    qualityStep: qualityStep ?? this.qualityStep,
    qualityStepCurve: qualityStepCurve ?? this.qualityStepCurve,
  );
}
