import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/cutout/cutout.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/video/video.dart';

/// How a session behaves: how far undo goes, and the policy of each tool.
@immutable
final class EditSessionPolicy {
  /// Creates a policy. A tool's own is the preset of [environment] when null.
  const EditSessionPolicy({
    required this.environment,
    this.historyDepth,
    this.undoCrossesTools = false,
    this.crop,
    this.adjust,
    this.paint,
    this.entities,
    this.cutout,
    this.video,
    this.motion,
  }) : assert(
         historyDepth == null || historyDepth > 0,
         'historyDepth must be positive.',
       );

  /// The preset for [environment]: in a browser undo is the editor's, for
  /// every step; elsewhere it is a tool's, for the steps made inside.
  EditSessionPolicy.forEnvironment(EditEnvironment environment)
    : this(
        environment: environment,
        undoCrossesTools: environment.platform == EditPlatform.web,
      );

  /// The preset for the platform it runs on.
  factory EditSessionPolicy.forPlatform() =>
      EditSessionPolicy.forEnvironment(EditEnvironment.forPlatform());

  /// Where the editor runs.
  final EditEnvironment environment;

  /// How many steps can be undone; the oldest are forgotten first. Null for
  /// all of them.
  final int? historyDepth;

  /// Whether undo and redo inside a tool go on past where it was entered.
  /// Outside of a tool nothing stops them either way.
  final bool undoCrossesTools;

  /// The crop's.
  final CropPolicy? crop;

  /// The colour tools'.
  final AdjustPolicy? adjust;

  /// The paint's.
  final PaintPolicy? paint;

  /// The entities'. The preview and the result are drawn with its typefaces.
  final EntitiesPolicy? entities;

  /// The cutout's.
  final CutoutPolicy? cutout;

  /// The video tools'.
  final VideoEditPolicy? video;

  /// How the host's animated content comes out.
  final MotionPolicy? motion;

  /// [video], or the preset for the [environment]; null where no video is
  /// edited.
  VideoEditPolicy? get videoHere =>
      video ?? VideoEditPolicy.forEnvironment(environment);
}
