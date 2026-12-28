import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../render_fixtures.dart';

/// Pictures the tools with passes of their own are tried on.
abstract final class PassFixtures {
  /// The size of [detail].
  static const MediaDimensions size = MediaDimensions(160, 120);

  /// Soft shades with small spots and hard edges on them: something for every
  /// kernel, in units of [size].
  static void detail(ui.Canvas canvas) {
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 160, 120),
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset.zero,
          const ui.Offset(160, 120),
          const [
            ui.Color(0xFFE0B090),
            ui.Color(0xFF906040),
            ui.Color(0xFF405070),
          ],
          const [0, 0.5, 1],
        ),
    );
    for (var index = 0; index < 40; index++) {
      canvas.drawCircle(
        ui.Offset(index * 37 % 160, index * 53 % 120),
        1.5 + index % 4,
        ui.Paint()
          ..color = index.isEven
              ? const ui.Color(0xFF5A3020)
              : const ui.Color(0xFFF0E0D0),
      );
    }
    canvas.drawRect(
      const ui.Rect.fromLTWH(60, 20, 30, 80),
      ui.Paint()
        ..isAntiAlias = false
        ..color = const ui.Color(0xFF208060),
    );
  }

  /// A recipe over a picture of [source].
  static EditRecipe recipe(
    AdjustPart? adjust, {
    MediaDimensions source = size,
  }) => EditRecipe(source: RecipeSource(source), adjust: adjust);

  /// The pixels of the still of [adjust] over what [paint] draws in units of
  /// [size], [scale] times as large.
  static Future<PixelImage> still(
    AdjustPart? adjust, {
    double scale = 1,
    void Function(ui.Canvas canvas) paint = detail,
  }) async {
    final image = RenderFixtures.draw(size, paint, scale: scale);
    try {
      final still = await EditRender.still(
        source: EditSource.image(image),
        recipe: recipe(
          adjust,
          source: MediaDimensions(image.width, image.height),
        ),
        output: const OutputSpec(format: StillFormat.png, alpha: true),
        encoder: FakePixelEncoder(),
      );
      return FakePixelEncoder.decode(still.bytes!);
    } finally {
      image.dispose();
    }
  }

  /// A settled preview of [adjust] over [detail].
  static Future<EditPreview> preview(
    AdjustPart? adjust, {
    double scale = 1,
    int maxSide = 160,
  }) async {
    final image = RenderFixtures.draw(size, detail, scale: scale);
    addTearDown(image.dispose);
    final preview = await EditPreview.load(
      EditSource.image(image),
      maxSide: maxSide,
      recipe: recipe(
        adjust,
        source: MediaDimensions(image.width, image.height),
      ),
    );
    addTearDown(preview.dispose);
    await settle(preview);
    return preview;
  }

  /// Waits until [preview] shows all of its recipe.
  static Future<void> settle(EditPreview preview) async {
    while (!preview.isSettled) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(preview.failure, isNull);
  }

  /// The pixels [preview] shows at [side] on the longer side.
  static Future<PixelImage> shownAt(EditPreview preview, int side) async {
    final size = preview.frame.size;
    final image = RenderFixtures.draw(
      MediaDimensions(size.width.round(), size.height.round()),
      (canvas) => preview.paint(canvas, size),
      scale: side / size.longestSide,
    );
    try {
      return await PixelImage.read(image);
    } finally {
      image.dispose();
    }
  }

  /// Draws [preview] once, as a frame does, and returns how many images that
  /// made: what a slider's move costs beside the last pass.
  static int imagesOfAFrame(EditPreview preview) {
    var made = 0;
    final before = ui.Image.onCreate;
    ui.Image.onCreate = (_) => made++;
    final recorder = ui.PictureRecorder();
    preview.paint(ui.Canvas(recorder), preview.frame.size);
    recorder.endRecording().dispose();
    ui.Image.onCreate = before;
    return made;
  }
}

/// How far two pictures are apart, of 255.
@immutable
final class PixelDifference {
  factory PixelDifference(PixelImage a, PixelImage b) {
    expect(a.size, b.size);
    var (most, sum) = (0, 0);
    for (var index = 0; index < a.rgba.length; index++) {
      final difference = (a.rgba[index] - b.rgba[index]).abs();
      most = math.max(most, difference);
      sum += difference;
    }
    return PixelDifference._(most, sum / a.rgba.length);
  }

  const PixelDifference._(this.most, this.mean);

  final int most;
  final double mean;

  @override
  String toString() => 'at most $most, $mean in the mean';
}

/// The formulas of the photo's own passes in Dart, over opaque pictures.
abstract final class PassReferences {
  /// A Gaussian of [sigma] pixels, the edges going on outside.
  static PixelImage blur(PixelImage image, double sigma) {
    final weights = [
      for (var far = 0; far <= (3 * sigma).floor(); far++)
        math.exp(-far * far / (2 * sigma * sigma)),
    ];
    final whole = weights.fold<double>(-1, (sum, weight) => sum + 2 * weight);
    PixelImage pass(PixelImage from, int dx, int dy) => map(from, (x, y, at) {
      final sum = [0.0, 0.0, 0.0];
      for (var far = 1 - weights.length; far < weights.length; far++) {
        final near = at(x + far * dx, y + far * dy);
        for (var channel = 0; channel < 3; channel++) {
          sum[channel] += near[channel] * weights[far.abs()] / whole;
        }
      }
      return sum;
    });
    return pass(pass(image, 1, 0), 0, 1);
  }

  /// [image] with each pixel made by [change], which reads the pixels around
  /// it, 0 to 1; outside, the edge goes on.
  static PixelImage map(
    PixelImage image,
    List<double> Function(int x, int y, List<double> Function(int, int) at)
    change,
  ) {
    final MediaDimensions(:width, :height) = image.size;
    List<double> at(int x, int y) {
      final index =
          (y.clamp(0, height - 1) * width + x.clamp(0, width - 1)) * 4;
      return [
        for (var channel = 0; channel < 3; channel++)
          image.rgba[index + channel] / 255,
      ];
    }

    final rgba = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final index = (y * width + x) * 4;
        for (final (channel, value) in change(x, y, at).indexed) {
          rgba[index + channel] = (value.clamp(0.0, 1.0) * 255).round();
        }
        rgba[index + 3] = 255;
      }
    }
    return PixelImage(size: image.size, rgba: rgba);
  }

  /// How strong [blur] is at [x], [y] of a picture of [size].
  static double maskOf(
    RegionalBlur blur,
    MediaDimensions size,
    double x,
    double y,
  ) {
    final dx = x - blur.centerX * size.width;
    final dy = y - blur.centerY * size.height;
    final angle = blur.angle.radians;
    final far = switch (blur.shape) {
      RegionalBlurShape.radial => math.sqrt(dx * dx + dy * dy),
      RegionalBlurShape.linear =>
        (dy * math.cos(angle) - dx * math.sin(angle)).abs(),
    };
    final side = math.min(size.width, size.height);
    final t = ((far / side - blur.falloff) / (blur.size - blur.falloff)).clamp(
      0.0,
      1.0,
    );
    return t * t * (3 - 2 * t);
  }
}
