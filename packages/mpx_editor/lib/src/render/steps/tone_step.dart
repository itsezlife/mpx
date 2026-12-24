import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// Colours each pixel by itself: curves, shadows and highlights, contrast,
/// fade, saturation, tints, exposure, warmth, grain, vignette, in that order
/// in one pass.
///
/// Its part is the adjust part without the tools that have a step of their
/// own, so moving one of those leaves this one's value as it was.
///
/// The pass draws straight to the canvas, so a slider's every move costs one
/// draw and no intermediate. The curves come in a small table, drawn again when
/// a curve moves.
final class ToneStep extends RenderStep<AdjustPart> {
  static const Set<AdjustTool> _elsewhere = {
    AdjustTool.skin,
    AdjustTool.enhance,
    AdjustTool.sharpen,
  };

  final StepShader _shader = StepShader('tone');

  @override
  AdjustPart? partOf(EditRecipe recipe) {
    final adjust = recipe.adjust;
    if (adjust == null) return null;
    final part = AdjustPart(
      values: {
        for (final MapEntry(key: tool, :value) in adjust.values.entries)
          if (!_elsewhere.contains(tool)) tool: value,
      },
      tints: adjust.tints,
      curves: adjust.curves,
    );
    return part.isIdentity ? null : part;
  }

  @override
  Future<void>? prepare(
    AdjustPart part,
    RenderScope scope,
    RenderBelow below,
  ) => _shader.load();

  @override
  void paint(
    ui.Canvas canvas,
    AdjustPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final cells = ToneValues.grainCells(scope.sourceSize);
    final curves = part.curves;
    final picture = (below.image, ui.FilterQuality.medium);
    _shader.draw(
      canvas,
      scope.fill,
      floats: [
        scope.bounds.width,
        scope.bounds.height,
        cells.x,
        cells.y,
        ...ToneValues.of(part).toFloats(),
        if (curves.isIdentity) 0 else 1,
      ],
      images: [
        picture,
        // A sampler must have an image, also one that is not read.
        if (curves.isIdentity)
          picture
        else
          (
            images.of('curves', curves, () => _tableOf(curves)),
            ui.FilterQuality.low,
          ),
      ],
    );
  }

  // Drawn rather than decoded: an image from bytes comes a frame or more
  // later, and the picture would fall behind the finger on the curve.
  static ui.Image _tableOf(ToneCurves curves) {
    final PixelImage(:size, :rgba) = ToneCurveTable.of(curves).pixels;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..isAntiAlias = false;
    for (var y = 0; y < size.height; y++) {
      for (var x = 0; x < size.width; x++) {
        final index = (y * size.width + x) * 4;
        paint.color = ui.Color.fromARGB(
          255,
          rgba[index],
          rgba[index + 1],
          rgba[index + 2],
        );
        canvas.drawRect(
          ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
          paint,
        );
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(size.width, size.height);
    picture.dispose();
    return image;
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}
