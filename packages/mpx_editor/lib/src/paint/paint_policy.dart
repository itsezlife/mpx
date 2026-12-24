import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/paint/paint_gestures.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/stroke/stroke.dart';

/// How painting answers to the user. Every cell is a host's to change.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | [reshapes]: a shape once let go of | is final | can be taken again | can be taken again | can be taken again |
/// | [dynamics]: a faster hand draws | wider | thinner | even | even |
/// | [step] | 5 | 2 | 2 | 12 |
/// | sizes | of the width | of the longer side | 1 to 25 px | 2 to 32 px |
/// | [maxItems] | 1000 | 500 | 1000 | 1000 |
/// | [fill]: a finger that rests | paints over everything | the same, taken back for 0.25 s | draws a dot | draws a dot |
/// | [recognition]: a pause at a stroke's end | offers a shape | nothing | nothing | nothing |
/// | [straightens]: Shift | nothing | nothing | nothing | draws straight |
/// | [snapping]: a shape moved or turned | stays free | snaps | stays free | stays free |
/// | [duplicate]: a copy lies | there is none | 10 % of the result away | a third of itself away | a third of itself away |
/// | [drawsShapes]: a chosen shape | is put in the middle | is put in the middle | is drawn from corner to corner | is drawn by a mouse, put for a finger |
/// | [keepsShape]: a corner of a shape | stretches it | stretches it | keeps its proportions without Ctrl | stretches it |
/// | [handleStep]: Shift on a handle | nothing | nothing | turns by 45° | nothing |
/// | [arrowHead]: the head of an arrow | grows in 240 ms | 200 ms | is there | 120 ms |
@immutable
final class PaintPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const PaintPolicy({
    this.sizes = const PaintSizes(12.5 / 2048, 98 / 2048, PaintSizeUnit.width),
    this.brushSizes = const {
      PaintBrush.eraser: PaintSizes(
        44 / 2048,
        165.5 / 2048,
        PaintSizeUnit.width,
      ),
      PaintBrush.blur: PaintSizes(44 / 2048, 165.5 / 2048, PaintSizeUnit.width),
    },
    this.step = 5,
    this.dynamics = const StrokeDynamics(slow: 0.6, fast: 1, fastSpeed: 0.6),
    this.dynamicBrushes = const {
      PaintBrush.pen,
      PaintBrush.marker,
      PaintBrush.neon,
    },
    this.reshapes = false,
    this.handleReach = 40,
    this.shapeReach = 30,
    this.tapReach = 12,
    this.maxItems = 1000,
    this.raster = PaintRaster.$Android,
    this.fill = const PaintFill(),
    this.recognition = const PaintRecognition(),
    this.straightens = false,
    this.snapping,
    this.duplicate,
    this.drawsShapes = false,
    this.keepsShape = false,
    this.handleStep,
    this.arrowHead = const PaintMotion(Duration(milliseconds: 240)),
  });

  /// Android's behaviour.
  static const PaintPolicy $Android = PaintPolicy();

  /// iOS's behaviour.
  static const PaintPolicy $IOS = PaintPolicy(
    sizes: PaintSizes(0.002, 0.07, PaintSizeUnit.longestSide),
    brushSizes: {
      PaintBrush.marker: PaintSizes(0.01, 0.09, PaintSizeUnit.longestSide),
    },
    step: 2,
    dynamics: StrokeDynamics(slow: 1, fast: 0.5, fastSpeed: 3),
    dynamicBrushes: {PaintBrush.pen, PaintBrush.arrow},
    reshapes: true,
    handleReach: 22,
    shapeReach: 14,
    maxItems: 500,
    raster: PaintRaster.$IOS,
    fill: PaintFill.$IOS,
    recognition: null,
    snapping: CanvasSnapping.$IOSShapes,
    duplicate: PaintDuplicate(0.1, PaintDuplicateUnit.result),
    arrowHead: PaintMotion(Duration(milliseconds: 200), Curves.easeInOut),
  );

  /// The behaviour of macOS, Windows and Linux.
  static const PaintPolicy $Desktop = PaintPolicy(
    sizes: PaintSizes(3.4, 25, PaintSizeUnit.pixel),
    brushSizes: {PaintBrush.blur: PaintSizes(10.2, 75, PaintSizeUnit.pixel)},
    step: 2,
    dynamicBrushes: {},
    reshapes: true,
    handleReach: 10,
    shapeReach: 4,
    tapReach: 2,
    raster: PaintRaster.$Desktop,
    fill: null,
    recognition: null,
    duplicate: PaintDuplicate(1 / 3, PaintDuplicateUnit.shape),
    drawsShapes: true,
    keepsShape: true,
    handleStep: 45,
    arrowHead: PaintMotion.none,
  );

  /// A browser's behaviour, on a phone or a computer; [forEnvironment] gives
  /// a finger larger places to touch.
  static const PaintPolicy $Web = PaintPolicy(
    sizes: PaintSizes(2, 32, PaintSizeUnit.pixel),
    brushSizes: {},
    step: 12,
    dynamicBrushes: {},
    reshapes: true,
    handleReach: 10,
    shapeReach: 4,
    tapReach: 2,
    raster: PaintRaster.$Web,
    fill: null,
    recognition: null,
    straightens: true,
    duplicate: PaintDuplicate(1 / 3, PaintDuplicateUnit.shape),
    drawsShapes: true,
    arrowHead: PaintMotion(Duration(milliseconds: 120)),
  );

  /// The preset for [environment].
  static PaintPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => switch (environment.input) {
          EditInputClass.pointer => $Web,
          EditInputClass.touch => $Web.copyWith(
            handleReach: 24,
            shapeReach: 14,
            tapReach: 12,
            drawsShapes: false,
          ),
        },
      };

  /// The sizes of a brush that is not in [brushSizes], and of a shape's line.
  final PaintSizes sizes;

  /// The brushes with sizes of their own.
  final Map<PaintBrush, PaintSizes> brushSizes;

  /// The least way between two points of a stroke, in logical pixels. A
  /// thinner line has its points as close as it is thin.
  final double step;

  /// How the width follows the hand, for the [dynamicBrushes]. A pen's
  /// pressure counts before its speed.
  final StrokeDynamics dynamics;

  /// The brushes whose width follows the hand; the others draw evenly.
  final Set<PaintBrush> dynamicBrushes;

  /// Whether a tap on a shape that was let go of selects it again. A tap
  /// anywhere else, or on any shape where this is off, is a dot.
  final bool reshapes;

  /// How far from a handle it is still held, in logical pixels.
  final double handleReach;

  /// How far from a selected shape it is still held, in logical pixels.
  final double shapeReach;

  /// How far from a shape a tap still selects it, in logical pixels.
  final double tapReach;

  /// The most strokes and shapes: what bounds the time a whole picture takes
  /// to be drawn again. Past it nothing is added until something is undone or
  /// cleared.
  final int maxItems;

  /// How finished strokes are kept for the screen.
  final PaintRaster raster;

  /// How a resting finger paints over everything; null for not at all.
  final PaintFill? fill;

  /// How a pen's or a marker's stroke becomes a shape; null for not at all.
  final PaintRecognition? recognition;

  /// Whether a stroke goes straight while Shift is held, at multiples of 45
  /// degrees as seen.
  final bool straightens;

  /// How a shape that is moved or turned snaps; null for not at all. An arrow
  /// never does.
  final CanvasSnapping? snapping;

  /// Where the copy of a shape goes; null when shapes are not copied.
  final PaintDuplicate? duplicate;

  /// Whether a chosen shape is drawn from corner to corner, or put where a
  /// click is; else it is put in the middle at once.
  final bool drawsShapes;

  /// Whether a corner keeps the proportions of a shape, and only with Ctrl, on
  /// an Apple system Cmd, width and height go apart; else they always do.
  final bool keepsShape;

  /// At which angles a handle that turns stops while Shift is held, in degrees
  /// between them as seen: a star only turns then, an arrow's end stays as far
  /// as the pointer. Null where the key says nothing.
  final double? handleStep;

  /// How the arrow brush's head grows once the finger lifts.
  final PaintMotion arrowHead;

  /// The sizes of [brush].
  PaintSizes sizesOf(PaintBrush brush) => brushSizes[brush] ?? sizes;

  /// This policy with the given fields replaced. What may be null is given as
  /// a function, so that it can be taken away: `fill: () => null`.
  PaintPolicy copyWith({
    PaintSizes? sizes,
    Map<PaintBrush, PaintSizes>? brushSizes,
    double? step,
    StrokeDynamics? dynamics,
    Set<PaintBrush>? dynamicBrushes,
    bool? reshapes,
    double? handleReach,
    double? shapeReach,
    double? tapReach,
    int? maxItems,
    PaintRaster? raster,
    PaintFill? Function()? fill,
    PaintRecognition? Function()? recognition,
    bool? straightens,
    CanvasSnapping? Function()? snapping,
    PaintDuplicate? Function()? duplicate,
    bool? drawsShapes,
    bool? keepsShape,
    double? Function()? handleStep,
    PaintMotion? arrowHead,
  }) => PaintPolicy(
    sizes: sizes ?? this.sizes,
    brushSizes: brushSizes ?? this.brushSizes,
    step: step ?? this.step,
    dynamics: dynamics ?? this.dynamics,
    dynamicBrushes: dynamicBrushes ?? this.dynamicBrushes,
    reshapes: reshapes ?? this.reshapes,
    handleReach: handleReach ?? this.handleReach,
    shapeReach: shapeReach ?? this.shapeReach,
    tapReach: tapReach ?? this.tapReach,
    maxItems: maxItems ?? this.maxItems,
    raster: raster ?? this.raster,
    fill: fill == null ? this.fill : fill(),
    recognition: recognition == null ? this.recognition : recognition(),
    straightens: straightens ?? this.straightens,
    snapping: snapping == null ? this.snapping : snapping(),
    duplicate: duplicate == null ? this.duplicate : duplicate(),
    drawsShapes: drawsShapes ?? this.drawsShapes,
    keepsShape: keepsShape ?? this.keepsShape,
    handleStep: handleStep == null ? this.handleStep : handleStep(),
    arrowHead: arrowHead ?? this.arrowHead,
  );

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is PaintPolicy &&
          other.sizes == sizes &&
          mapEquals(other.brushSizes, brushSizes) &&
          other.step == step &&
          other.dynamics == dynamics &&
          setEquals(other.dynamicBrushes, dynamicBrushes) &&
          other.reshapes == reshapes &&
          other.handleReach == handleReach &&
          other.shapeReach == shapeReach &&
          other.tapReach == tapReach &&
          other.maxItems == maxItems &&
          other.raster == raster &&
          other.fill == fill &&
          other.recognition == recognition &&
          other.straightens == straightens &&
          other.snapping == snapping &&
          other.duplicate == duplicate &&
          other.drawsShapes == drawsShapes &&
          other.keepsShape == keepsShape &&
          other.handleStep == handleStep &&
          other.arrowHead == arrowHead;

  @override
  int get hashCode => Object.hash(
    sizes,
    Object.hashAllUnordered(brushSizes.keys),
    step,
    dynamics,
    Object.hashAllUnordered(dynamicBrushes),
    reshapes,
    handleReach,
    shapeReach,
    tapReach,
    maxItems,
    raster,
    fill,
    recognition,
    straightens,
    snapping,
    duplicate,
    drawsShapes,
    keepsShape,
    handleStep,
    arrowHead,
  );
}

/// How a preview keeps the strokes that are finished, so that a stroke in
/// progress, or an undo, does not draw them all again.
///
/// They are folded into images: one with everything under the newest item,
/// and a few earlier ones, the checkpoints, that an undo falls back to. Only
/// the screen is drawn from them; an export draws every stroke itself.
@immutable
final class PaintRaster {
  /// Creates the values; the defaults are [$Android]'s.
  const PaintRaster({
    this.maxSide = 2560,
    this.checkpointEvery = 16,
    this.checkpoints = 2,
    this.looseItems = 8,
    this.rest = const Duration(milliseconds: 120),
  }) : assert(maxSide > 0, 'An image has a size'),
       assert(checkpointEvery > 0, 'Checkpoints lie some items apart'),
       assert(checkpoints >= 0, 'The count of checkpoints is not negative'),
       assert(looseItems > 0, 'The item in progress is never folded');

  /// Android's.
  static const PaintRaster $Android = PaintRaster();

  /// iOS's.
  static const PaintRaster $IOS = PaintRaster(
    maxSide: 1920,
    checkpointEvery: 8,
    checkpoints: 3,
    looseItems: 4,
  );

  /// That of macOS, Windows and Linux.
  static const PaintRaster $Desktop = PaintRaster();

  /// A browser's.
  static const PaintRaster $Web = PaintRaster(maxSide: 1920);

  /// The preset for the platform the code runs on.
  static PaintRaster get platform =>
      PaintPolicy.forEnvironment(EditEnvironment.forPlatform()).raster;

  /// The longest side of an image. The images are never larger than the
  /// picture they lie over is on screen.
  final int maxSide;

  /// How many items lie between two checkpoints.
  final int checkpointEvery;

  /// How many checkpoints are kept; each is an image of its own in memory.
  final int checkpoints;

  /// How many finished items may be drawn one by one in every frame. More are
  /// folded at once, in the frame that finds them.
  final int looseItems;

  /// How long nothing changes before finished items are folded.
  final Duration rest;

  @override
  bool operator ==(Object other) =>
      other is PaintRaster &&
      other.maxSide == maxSide &&
      other.checkpointEvery == checkpointEvery &&
      other.checkpoints == checkpoints &&
      other.looseItems == looseItems &&
      other.rest == rest;

  @override
  int get hashCode =>
      Object.hash(maxSide, checkpointEvery, checkpoints, looseItems, rest);
}
