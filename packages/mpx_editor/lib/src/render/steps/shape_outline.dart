import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render_content.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// A white copy of a shape, wider all around: laid under it, its outline.
///
/// It is measured in source pixels, so a preview and a still have the same
/// one. A wide one is worked out on a reduced copy: its edge is smooth, and
/// stretched it cannot be told from the full one.
abstract final class ShapeOutline {
  /// What [draw] draws with: a step loads it in `prepare`.
  static final StepShader shader = StepShader('dilate');

  // In texels; twice as much would cost eight times as much.
  static const double _widest = 48;

  // What draws the edge together again to about a texel.
  static const double _contrast = 3;

  /// The size to draw the shape at for an outline of [width].
  static MediaDimensions sizeFor(RenderScope scope, double width) {
    final texels = width * scope.scale;
    // Halves only, so that a slider does not change it at every move.
    var reduction = 1.0;
    while (texels * reduction > _widest) {
      reduction /= 2;
    }
    return scope.pixels.scaled(reduction);
  }

  /// [shape], the whole picture at any size, [width] source pixels wider all
  /// around and white. The caller disposes it.
  static ui.Image draw(RenderScope scope, ui.Image shape, double width) {
    final size = MediaDimensions(shape.width, shape.height);
    final texels = width * size.width / scope.sourceSize.width;
    final passes = math.max(1, (math.log(texels) / math.ln2).ceil());
    // Each ring half as wide as the one before, all of them [width] together.
    final whole = 1 - math.pow(0.5, passes);
    var image = shape;
    for (var pass = 1; pass <= passes; pass++) {
      final radius = width * math.pow(0.5, pass) / whole;
      final from = image;
      image = scope.rasterize(
        (canvas) => shader.draw(
          canvas,
          scope.fill,
          floats: [
            scope.bounds.width,
            scope.bounds.height,
            radius / scope.bounds.width,
            radius / scope.bounds.height,
            if (pass.isOdd) 0 else math.pi / 16,
            if (pass == passes) _contrast else 1,
          ],
          images: [(from, ui.FilterQuality.low)],
        ),
        size: size,
      );
      if (!identical(from, shape)) from.dispose();
    }
    return image;
  }
}
