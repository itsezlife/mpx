import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/picture_blur.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// Sharpens edges. Its part is the tool's strength.
///
/// One pass that reads the four neighbours of each pixel and keeps nothing.
final class SharpenStep extends RenderStep<double> {
  final StepShader _shader = StepShader('sharpen');

  @override
  double? partOf(EditRecipe recipe) =>
      recipe.adjust?.values[AdjustTool.sharpen];

  @override
  Future<void>? prepare(double part, RenderScope scope, RenderBelow below) =>
      _shader.load();

  @override
  void paint(
    ui.Canvas canvas,
    double part,
    RenderScope scope,
    RenderBelow below,
  ) {
    // A kernel pixel in the pixels of this picture.
    final pixel = PictureBlur.kernelPixel(scope.sourceSize) * scope.scale;
    // A reduced picture has no neighbour that near. Its own nearest ones, a
    // whole pixel away, stand out more by the square of the way: that much
    // less of them is what the reduced copy of the sharpened original shows.
    final step = math.max(1, pixel);
    final share = math.min(1, pixel * pixel);
    _shader.draw(
      canvas,
      scope.fill,
      floats: [
        scope.bounds.width,
        scope.bounds.height,
        step / scope.pixels.width,
        step / scope.pixels.height,
        (0.11 + part * 0.6) * share,
      ],
      images: [(below.image, ui.FilterQuality.medium)],
    );
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}
