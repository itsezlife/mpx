import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/render_content.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';
import 'package:mpx_editor/src/render/steps/step_shader.dart';

/// Evens out local contrast, tile by tile. Its part is the tool's strength.
///
/// What it does to each brightness is learned from the picture below
/// (`EnhanceTable`), read back from a reduced copy. That is done once for a
/// picture; the strength is a number of the one pass, so moving it reads
/// nothing again. While the picture below changes, by the skin tool alone, the
/// table before it serves until the new one is there.
final class EnhanceStep extends RenderStep<double> {
  final StepShader _shader = StepShader('enhance');

  ui.Image? _table;
  Object? _learnedFrom;

  @override
  double? partOf(EditRecipe recipe) =>
      recipe.adjust?.values[AdjustTool.enhance];

  @override
  Future<void>? prepare(double part, RenderScope scope, RenderBelow below) {
    final key = below.key;
    if (_table != null && _learnedFrom == key) return _shader.load();
    // Drawn before anything is awaited: what is below may be another picture
    // by then.
    return _learn(
      key,
      scope.rasterize(
        below.paint,
        size: scope.pixels.within(EnhanceTable.sampleSide),
      ),
    );
  }

  Future<void> _learn(Object key, ui.Image copy) async {
    final PixelImage pixels;
    try {
      await _shader.load();
      pixels = await PixelImage.read(copy);
    } finally {
      copy.dispose();
    }
    final table = await _imageOf(EnhanceTable.of(pixels).pixels);
    _table?.dispose();
    _table = table;
    _learnedFrom = key;
  }

  static Future<ui.Image> _imageOf(PixelImage pixels) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels.rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: pixels.size.width,
      height: pixels.size.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  @override
  void paint(
    ui.Canvas canvas,
    double part,
    RenderScope scope,
    RenderBelow below,
  ) => _shader.draw(
    canvas,
    scope.fill,
    floats: [scope.bounds.width, scope.bounds.height, part],
    images: [
      (below.image, ui.FilterQuality.medium),
      (_table!, ui.FilterQuality.low),
    ],
  );

  @override
  void dispose() {
    _shader.dispose();
    _table?.dispose();
    super.dispose();
  }
}
