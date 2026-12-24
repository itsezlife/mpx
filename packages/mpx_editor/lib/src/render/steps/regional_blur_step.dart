import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/picture_blur.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// Blurs the coloured picture outside a sharp region.
///
/// The blurred copy is kept while the picture below and the strength are the
/// same, so moving, turning and sizing the region costs one draw.
final class RegionalBlurStep extends RenderStep<RegionalBlur> {
  /// The blur at full strength, in kernel pixels.
  static const double _fullSigma = 6;

  final StepShader _shader = StepShader('regional_blur');

  @override
  RegionalBlur? partOf(EditRecipe recipe) => recipe.adjust?.blur;

  @override
  Future<void>? prepare(
    RegionalBlur part,
    RenderScope scope,
    RenderBelow below,
  ) => StepShader.loadAll([_shader, PictureBlur.shader]);

  @override
  void paint(
    ui.Canvas canvas,
    RegionalBlur part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final sigma =
        part.intensity * _fullSigma * PictureBlur.kernelPixel(scope.sourceSize);
    final blurred = images.of('blurred', (
      below.key,
      sigma,
    ), () => PictureBlur.draw(scope, below.image, sigma: sigma));
    final size = scope.bounds.size;
    final angle = part.angle.radians;
    final isBand = part.shape == RegionalBlurShape.linear;
    _shader.draw(
      canvas,
      scope.fill,
      floats: [
        size.width,
        size.height,
        part.centerX * size.width,
        part.centerY * size.height,
        if (isBand) ...[-math.sin(angle), math.cos(angle)] else ...[0, 0],
        part.falloff * size.shortestSide,
        part.size * size.shortestSide,
      ],
      images: [
        (below.image, ui.FilterQuality.medium),
        (blurred, ui.FilterQuality.low),
      ],
    );
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}
