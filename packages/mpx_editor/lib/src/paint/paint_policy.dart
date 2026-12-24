import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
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
  );

  /// The behaviour of macOS, Windows and Linux.
  static const PaintPolicy $Desktop = PaintPolicy(
    sizes: PaintSizes(1, 25, PaintSizeUnit.pixel),
    brushSizes: {},
    step: 2,
    dynamicBrushes: {},
    reshapes: true,
    handleReach: 10,
    shapeReach: 4,
    tapReach: 2,
    raster: PaintRaster.$Desktop,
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

  /// The sizes of [brush].
  PaintSizes sizesOf(PaintBrush brush) => brushSizes[brush] ?? sizes;

  /// This policy with the given fields replaced.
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
          other.raster == raster;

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
  static PaintRaster get platform => PaintPolicy.forEnvironment(
    EditEnvironment(
      platform: EditPlatform.from(defaultTargetPlatform),
      width: EditWidthClass.narrow,
      input: EditInputClass.forPlatform(defaultTargetPlatform),
    ),
  ).raster;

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
