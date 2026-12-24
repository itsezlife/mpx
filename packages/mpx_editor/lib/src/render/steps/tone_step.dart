import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Colours each pixel by itself: curves, shadows and highlights, contrast,
/// fade, saturation, tints, exposure, warmth, grain, vignette, in that order
/// in one pass.
///
/// Its part is the adjust part without the tools that have a step of their
/// own, so moving one of those leaves this one's value as it was.
///
/// The pass draws straight to the canvas, so a slider's every move costs one
/// draw and no intermediate. Curves are refused until they are built.
final class ToneStep extends RenderStep<AdjustPart> {
  static const String _asset = 'packages/mpx_editor/shaders/tone.frag';

  static const Set<AdjustTool> _elsewhere = {
    AdjustTool.skin,
    AdjustTool.enhance,
    AdjustTool.sharpen,
  };

  // One for all pictures: from the second on the first change shows at once.
  static ui.FragmentProgram? _program;

  ui.FragmentShader? _shader;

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
  Future<void>? prepare(AdjustPart part, RenderScope scope, RenderBelow below) {
    if (!part.curves.isIdentity) {
      throw const EditRenderFailed(
        EditRenderFailed.unsupportedEdit,
        detail: 'curves',
      );
    }
    return _program == null ? _load() : null;
  }

  static Future<void> _load() async {
    try {
      _program = await ui.FragmentProgram.fromAsset(_asset);
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(
          EditRenderFailed.notDrawn,
          detail: 'tone.frag',
          cause: error,
        ),
        stackTrace,
      );
    }
  }

  @override
  void paint(
    ui.Canvas canvas,
    AdjustPart part,
    RenderScope scope,
    RenderBelow below,
  ) {
    final cells = ToneValues.grainCells(scope.sourceSize);
    final shader = _shader ??= _program!.fragmentShader();
    final floats = [
      scope.bounds.width,
      scope.bounds.height,
      cells.x,
      cells.y,
      ...ToneValues.of(part).toFloats(),
    ];
    for (final (index, value) in floats.indexed) {
      shader.setFloat(index, value);
    }
    shader.setImageSampler(
      0,
      below.image,
      filterQuality: ui.FilterQuality.medium,
    );
    canvas.drawRect(scope.fill, ui.Paint()..shader = shader);
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }
}
