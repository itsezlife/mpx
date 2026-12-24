import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/steps/picture_blur.dart';
import 'package:mpx_editor/src/render/steps/render_step.dart';

/// Makes the mask file of a cut from what a segmenter found.
abstract final class CutoutMask {
  /// A PNG of [size], white where one of [subjects] is and black elsewhere.
  /// The edge is blurred by [blur], a part of the longer side, and then made
  /// [contrast] times as steep about its middle.
  ///
  /// Fails with an [EditRenderFailed].
  static Future<Uint8List> encode(
    MediaDimensions size,
    List<SegmentedInstance> subjects, {
    double blur = 0,
    double contrast = 1,
  }) async {
    await PictureBlur.shader.load();
    final hard = await _decode(size, _pixelsOf(size, subjects));
    ui.Image? soft;
    ui.Image? mask;
    try {
      final longer = size.width > size.height ? size.width : size.height;
      final scope = RenderScope(sourceSize: size, pixels: size);
      if (blur > 0) {
        soft = PictureBlur.draw(scope, hard, sigma: longer * blur);
      }
      final shift = 255 * (1 - contrast) / 2;
      final paint = ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..colorFilter = ui.ColorFilter.matrix([
          for (var channel = 0; channel < 3; channel++) ...[
            for (var from = 0; from < 4; from++) from == channel ? contrast : 0,
            shift,
          ],
          0, 0, 0, 0, 255, //
        ]);
      final from = soft ?? hard;
      mask = scope.rasterize(
        (canvas) => canvas.drawImageRect(
          from,
          ui.Offset.zero &
              ui.Size(from.width.toDouble(), from.height.toDouble()),
          scope.bounds,
          paint,
        ),
      );
      final png = await mask.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw const EditRenderFailed(EditRenderFailed.notDrawn);
      return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    } finally {
      hard.dispose();
      soft?.dispose();
      mask?.dispose();
    }
  }

  static Uint8List _pixelsOf(
    MediaDimensions size,
    List<SegmentedInstance> subjects,
  ) {
    final rgba = Uint8List(size.width * size.height * 4);
    for (var alpha = 3; alpha < rgba.length; alpha += 4) {
      rgba[alpha] = 0xFF;
    }
    for (final SegmentedInstance(:left, :top, size: part, :coverage)
        in subjects) {
      var from = 0;
      for (var row = 0; row < part.height; row++) {
        var at = ((top + row) * size.width + left) * 4;
        for (var column = 0; column < part.width; column++) {
          final value = coverage[from++];
          if (value > rgba[at]) {
            rgba[at] = value;
            rgba[at + 1] = value;
            rgba[at + 2] = value;
          }
          at += 4;
        }
      }
    }
    return rgba;
  }

  static Future<ui.Image> _decode(MediaDimensions size, Uint8List rgba) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: size.width,
      height: size.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    buffer.dispose();
    final codec = await descriptor.instantiateCodec();
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
      descriptor.dispose();
    }
  }
}
