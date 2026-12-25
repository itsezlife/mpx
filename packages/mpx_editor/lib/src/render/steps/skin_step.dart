import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/picture_blur.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// Softens skin: lights small dark spots up to what is around them. Its part
/// is the tool's strength.
///
/// What is around each pixel is one blurred copy, made once for the picture
/// below; the strength is a number of the last pass, so moving it makes
/// nothing again.
final class SkinStep extends RenderStep<double> {
  /// How far "around" reaches, as a part of the picture's width.
  static const double _reach = 0.006;

  final StepShader _detail = StepShader('skin_detail');
  final StepShader _soften = StepShader('skin');

  @override
  double? partOf(EditRecipe recipe) => recipe.adjust?.values[AdjustTool.skin];

  @override
  Future<void>? prepare(double part, RenderScope scope, RenderBelow below) =>
      StepShader.loadAll([_detail, _soften, PictureBlur.shader]);

  @override
  void paint(
    ui.Canvas canvas,
    double part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final around = images.of('around', below.key, () => _around(scope, below));
    final size = scope.bounds.size;
    _soften.draw(
      canvas,
      scope.fill,
      floats: [size.width, size.height, part],
      images: [
        (below.image, ui.FilterQuality.medium),
        (around, ui.FilterQuality.low),
      ],
    );
  }

  ui.Image _around(RenderScope scope, RenderBelow below) {
    final size = scope.bounds.size;
    final detail = scope.rasterize(
      (canvas) => _detail.draw(
        canvas,
        scope.fill,
        floats: [size.width, size.height],
        images: [(below.image, ui.FilterQuality.medium)],
      ),
    );
    final around = PictureBlur.draw(scope, detail, sigma: size.width * _reach);
    detail.dispose();
    return around;
  }

  @override
  void dispose() {
    _detail.dispose();
    _soften.dispose();
    super.dispose();
  }
}
