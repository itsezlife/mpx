import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_item_drawing.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/steps/paint_layers.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Lays the strokes and shapes over the coloured picture. An eraser takes from
/// this layer only, never from what is below.
///
/// A picture drawn once, a still, has every stroke drawn into it at its own
/// size. One drawn again and again keeps the finished strokes as images
/// ([PaintLayers]), so a stroke in progress costs itself only.
final class PaintStep extends RenderStep<PaintPart> {
  PaintLayers? _layers;

  @override
  PaintPart? partOf(EditRecipe recipe) => recipe.paint;

  /// Refuses a stroke that cannot be drawn: a brush of a later version, or
  /// the blur brush, which needs a blurred copy of what is below. When it has
  /// one, what the layers keep depends on `below.key` too.
  @override
  Future<void>? prepare(PaintPart part, RenderScope scope, RenderBelow below) {
    if (part.items.every(PaintItemDrawing.canDraw)) return null;
    throw const EditRenderFailed(
      EditRenderFailed.unsupportedEdit,
      detail: 'the blur brush',
    );
  }

  @override
  void paint(
    ui.Canvas canvas,
    PaintPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    below.paint(canvas);
    (_layers ??= PaintLayers(scope)).paint(canvas, part.items);
  }

  @override
  void dispose() {
    _layers?.dispose();
    super.dispose();
  }
}
