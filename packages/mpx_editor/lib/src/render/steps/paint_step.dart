import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_item_drawing.dart';
import 'package:mpx_editor/src/render/steps/paint_layers.dart';
import 'package:mpx_editor/src/render/steps/picture_blur.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// Lays the strokes and shapes over the coloured picture. An eraser takes from
/// this layer only, never from what is below; the blur brush shows what is
/// below blurred, not the paint under it.
///
/// A picture drawn once, a still, has every stroke drawn into it at its own
/// size. One drawn again and again keeps the finished strokes as images
/// ([PaintLayers]), so a stroke in progress costs itself only.
final class PaintStep extends RenderStep<PaintPart> {
  PaintLayers? _layers;

  @override
  PaintPart? partOf(EditRecipe recipe) => recipe.paint;

  /// The blur brush's Gaussian, as a part of the picture's longer side: strong
  /// enough to hide a face or a line of text.
  static const double _blurSigma = 1 / 80;

  @override
  Future<void>? prepare(PaintPart part, RenderScope scope, RenderBelow below) =>
      part.items.any(PaintItemDrawing.showsBelow)
      ? StepShader.loadAll([PictureBlur.shader])
      : null;

  @override
  void paint(
    ui.Canvas canvas,
    PaintPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    below.paint(canvas);
    final layers = _layers ??= PaintLayers(scope);
    if (!part.items.any(PaintItemDrawing.showsBelow)) {
      return layers.paint(canvas, part.items);
    }
    final sigma =
        math.max(scope.sourceSize.width, scope.sourceSize.height) * _blurSigma;
    layers.paint(
      canvas,
      part.items,
      below: below.key,
      blurred: images.of(
        'blurred',
        below.key,
        () => PictureBlur.draw(scope, below.image, sigma: sigma),
      ),
    );
  }

  @override
  void dispose() {
    _layers?.dispose();
    super.dispose();
  }
}
