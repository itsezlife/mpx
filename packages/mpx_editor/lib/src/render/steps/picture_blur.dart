import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// A blurred copy of a whole picture, for any step that shows one through a
/// mask.
///
/// A Gaussian in two passes, across and down. It is measured in source pixels,
/// so a preview and a still are blurred alike. A wide one runs on a reduced
/// copy, which costs less and cannot be told from the full one: a step keeps
/// the copy (see `RenderStep.images`) and draws it stretched over the picture
/// with smooth sampling.
///
/// ```dart
/// final copy = images.of(
///   'blurred',
///   (below.key, sigma),
///   () => PictureBlur.draw(scope, below.image, sigma: sigma),
/// );
/// ```
abstract final class PictureBlur {
  // The kernel ends at three sigmas, which is the shader's twelve texels at
  // the widest sigma it is given.
  static const double _widest = 4;

  /// What [draw] draws with, one for all pictures: a step loads it with its
  /// own in `prepare`.
  static final StepShader shader = StepShader('blur');

  /// One pixel of the picture as a kernel counts it, in source pixels: a pixel
  /// of the original at no more than 2560 on its longer side.
  static double kernelPixel(MediaDimensions source) =>
      math.max(1, math.max(source.width, source.height) / _kernelSide);

  static const int _kernelSide = 2560;

  /// [picture], the whole of it at any size, blurred by [sigma] source pixels.
  /// The caller disposes it.
  static ui.Image draw(
    RenderScope scope,
    ui.Image picture, {
    required double sigma,
  }) {
    var image = picture;
    void take(ui.Image next) {
      if (!identical(image, picture)) image.dispose();
      image = next;
    }

    double across() => sigma * image.width / scope.sourceSize.width;
    double down() => sigma * image.height / scope.sourceSize.height;

    while (math.max(across(), down()) > _widest) {
      final half = MediaDimensions(
        math.max(1, (image.width / 2).ceil()),
        math.max(1, (image.height / 2).ceil()),
      );
      if (half.width == image.width && half.height == image.height) break;
      // Halves only: smooth sampling between four pixels is their mean.
      take(
        scope.rasterize((canvas) => _stretch(canvas, scope, image), size: half),
      );
    }

    final size = MediaDimensions(image.width, image.height);
    take(
      scope.rasterize(
        (canvas) => _pass(canvas, scope, image, across(), isDown: false),
        size: size,
      ),
    );
    take(
      scope.rasterize(
        (canvas) => _pass(canvas, scope, image, down(), isDown: true),
        size: size,
      ),
    );
    return image;
  }

  static void _pass(
    ui.Canvas canvas,
    RenderScope scope,
    ui.Image image,
    double sigma, {
    required bool isDown,
  }) => shader.draw(
    canvas,
    scope.fill,
    floats: [
      scope.bounds.width,
      scope.bounds.height,
      if (isDown) 0 else 1 / image.width,
      if (isDown) 1 / image.height else 0,
      math.max(sigma, 0.01),
    ],
    images: [(image, ui.FilterQuality.none)],
  );

  static void _stretch(ui.Canvas canvas, RenderScope scope, ui.Image image) =>
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        scope.bounds,
        ui.Paint()
          ..isAntiAlias = false
          ..blendMode = ui.BlendMode.src
          ..filterQuality = ui.FilterQuality.low,
      );
}
