import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/paint_layers.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/shape_outline.dart';

/// Multiplies the alpha of everything below by the mask, then lays the outline
/// under what is left.
///
/// The mask is the base mask, or all of the picture without one, with the
/// strokes over it in their order. The outline is a white copy of what is
/// left, wider all around: up to [widestOutline] of the result's shorter
/// side. It ends at the picture's edge.
final class CutoutStep extends RenderStep<CutoutStepPart> {
  /// The outline at its widest, as a part of the result's shorter side.
  static const double widestOutline = 40 / 1080;

  PaintLayers? _layers;

  // The base mask as alpha, and whose it is.
  RecipeAssetId? _maskId;
  ui.Image? _mask;

  Map<MaskStroke, PaintItem> _items = Map.identity();
  bool _disposed = false;

  @override
  CutoutStepPart? partOf(EditRecipe recipe) => switch (recipe.cutout) {
    null => null,
    final cutout => CutoutStepPart(
      cutout: cutout,
      outlineWidth: cutout.outline * widestOutline * _shorterSideOf(recipe),
    ),
  };

  static double _shorterSideOf(EditRecipe recipe) =>
      switch (recipe.geometry?.size) {
        null =>
          math
              .min(recipe.source.size.width, recipe.source.size.height)
              .toDouble(),
        final size => math.min(size.width, size.height),
      };

  @override
  Future<void>? prepare(
    CutoutStepPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final shader = part.outlineWidth > 0 ? ShapeOutline.shader.load() : null;
    final id = part.cutout.baseMask;
    final mask = id == null || id == _maskId ? null : _loadMask(id, scope);
    if (shader == null || mask == null) return shader ?? mask;
    return Future.wait([shader, mask]);
  }

  Future<void> _loadMask(RecipeAssetId id, RenderScope scope) async {
    final grey = await scope.content.loadAsset(
      id,
      maxSide: math.max(scope.pixels.width, scope.pixels.height),
    );
    try {
      if (_disposed) return;
      final mask = scope.rasterize((canvas) {
        canvas.saveLayer(
          scope.fill,
          ui.Paint()
            ..colorFilter = const ui.ColorFilter.matrix([
              0, 0, 0, 0, 255, //
              0, 0, 0, 0, 255, //
              0, 0, 0, 0, 255, //
              1, 0, 0, 0, 0, //
            ]),
        );
        scope.paintImage(canvas, grey);
        canvas.restore();
      }, size: MediaDimensions(grey.width, grey.height));
      _mask?.dispose();
      _mask = mask;
      _maskId = id;
    } finally {
      grey.dispose();
    }
  }

  @override
  void paint(
    ui.Canvas canvas,
    CutoutStepPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    if (scope.ghost > 0) {
      canvas.saveLayer(
        scope.fill,
        ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, scope.ghost),
      );
      below.paint(canvas);
      canvas.restore();
    }
    if (part.outlineWidth > 0) {
      scope.paintImage(canvas, _outlineOf(part, scope, below));
    }
    _paintCut(canvas, part.cutout, scope, below);
  }

  ui.Image _outlineOf(
    CutoutStepPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final CutoutStepPart(:cutout, :outlineWidth) = part;
    final size = ShapeOutline.sizeFor(scope, outlineWidth);
    // Without the outline's own width: a slider moves that alone.
    final key = (below.key, cutout.copyWith(outline: 0), size);
    return images.of(
      'outline',
      (key, outlineWidth),
      () => ShapeOutline.draw(
        scope,
        images.of(
          'shape',
          key,
          () => scope.rasterize(
            (canvas) => _paintCut(canvas, cutout, scope, below),
            size: size,
          ),
        ),
        outlineWidth,
      ),
    );
  }

  void _paintCut(
    ui.Canvas canvas,
    CutoutPart cutout,
    RenderScope scope,
    RenderBelow below,
  ) {
    if (cutout.baseMask == null && cutout.strokes.isEmpty) {
      return below.paint(canvas);
    }
    canvas.saveLayer(scope.fill, ui.Paint());
    below.paint(canvas);
    canvas.saveLayer(scope.fill, ui.Paint()..blendMode = ui.BlendMode.dstIn);
    final mask = cutout.baseMask == null ? null : _mask;
    (_layers ??= PaintLayers(scope)).paint(
      canvas,
      _itemsOf(cutout.strokes),
      ground: (
        key: cutout.baseMask,
        paint: (canvas) => mask == null
            ? canvas.drawRect(scope.fill, ui.Paint()..color = _white)
            : scope.paintImage(canvas, mask),
      ),
    );
    canvas
      ..restore()
      ..restore();
  }

  static const ui.Color _white = ui.Color(0xFFFFFFFF);

  // The same items for the same strokes, or the layers would draw them anew.
  List<PaintItem> _itemsOf(List<MaskStroke> strokes) {
    final items = Map<MaskStroke, PaintItem>.identity();
    for (final stroke in strokes) {
      items[stroke] =
          _items[stroke] ??
          PaintItem.stroke(
            brush: switch (stroke.mode) {
              MaskMode.erase => PaintBrush.eraser,
              MaskMode.restore => PaintBrush.pen,
            },
            color: const EditColor(0xFFFFFFFF),
            size: stroke.size,
            path: stroke.path,
          );
    }
    _items = items;
    return [for (final stroke in strokes) items[stroke]!];
  }

  @override
  void dispose() {
    _disposed = true;
    _layers?.dispose();
    _mask?.dispose();
    _mask = null;
    super.dispose();
  }
}

/// What the cutout draws from: the part, and how wide its outline is in this
/// recipe's crop.
@immutable
final class CutoutStepPart {
  /// Creates the part.
  const CutoutStepPart({required this.cutout, required this.outlineWidth});

  /// The part of the recipe.
  final CutoutPart cutout;

  /// In source pixels; 0 for none.
  final double outlineWidth;

  @override
  bool operator ==(Object other) =>
      other is CutoutStepPart &&
      other.cutout == cutout &&
      other.outlineWidth == outlineWidth;

  @override
  int get hashCode => Object.hash(cutout, outlineWidth);
}
