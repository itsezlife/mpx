import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// An edited still from end to end, on the device's own decoder, GPU and
/// encoder: what the editor's tests cannot see with their software renderer.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('mpx_edited_'));
  tearDown(() => directory.deleteSync(recursive: true));

  Future<PixelImage> decode(String path) async {
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    try {
      return await PixelImage.read(image);
    } finally {
      image.dispose();
    }
  }

  List<int> at(PixelImage image, int x, int y) =>
      image.rgba.sublist((y * image.size.width + x) * 4).take(4).toList();

  void expectColor(PixelImage image, int x, int y, List<int> color) {
    final actual = at(image, x, y);
    for (var channel = 0; channel < 4; channel++) {
      expect(
        actual[channel],
        closeTo(color[channel], 12),
        reason: 'at $x, $y: $actual',
      );
    }
  }

  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];

  test('a photo stored on its side is cropped and turned', () async {
    final source = File('${directory.path}/sideways.jpg')
      ..writeAsBytesSync(_sidewaysJpeg);
    final output = '${directory.path}/edited.jpg';
    final preview = await EditPreview.load(
      EditSource.file(source.path),
      maxSide: 2000,
    );
    addTearDown(preview.dispose);
    expect(preview.sourceSize, const MediaDimensions(32, 64));

    // Upright it is red over blue; the middle square, a turn clockwise, has
    // the red on the right.
    preview.recipe = preview.recipe.withGeometry(
      GeometryPart(
        center: SourcePoint(16, 32),
        size: SourceSize(32, 32),
        quarterTurns: 1,
      ),
    );
    final still = await EditRender.still(
      source: EditSource.file(source.path),
      recipe: preview.recipe,
      output: const OutputSpec(maxSide: 320, upscale: true),
      encoder: const PlatformPixelEncoder(),
      outputPath: output,
    );

    expect(still.path, output);
    expect(still.format, StillFormat.jpeg);
    expect(still.byteSize, File(output).lengthSync());
    final pixels = await decode(output);
    expect(pixels.size, const MediaDimensions(320, 320));
    for (final y in [2, 160, 317]) {
      expectColor(pixels, 2, y, blue);
      expectColor(pixels, 317, y, red);
    }

    // The preview draws the same.
    final recorder = ui.PictureRecorder();
    preview.paint(ui.Canvas(recorder), const ui.Size(320, 320));
    final image = await recorder.endRecording().toImage(320, 320);
    addTearDown(image.dispose);
    final shown = await PixelImage.read(image);
    var difference = 0;
    for (var index = 0; index < shown.rgba.length; index++) {
      difference += (shown.rgba[index] - pixels.rgba[index]).abs();
    }
    expect(difference / shown.rgba.length, lessThan(2), reason: 'mean of 255');
  });

  test('a round one keeps its corners clear', () async {
    final source = File('${directory.path}/sideways.jpg')
      ..writeAsBytesSync(_sidewaysJpeg);
    final output = '${directory.path}/round';

    final still = await EditRender.still(
      source: EditSource.file(source.path),
      recipe: EditRecipe(
        source: const RecipeSource(MediaDimensions(32, 64)),
        geometry: GeometryPart(
          center: SourcePoint(16, 32),
          size: SourceSize(20, 20),
          angle: EditAngle.degrees(45),
        ),
      ),
      output: const OutputSpec(
        maxSide: 512,
        upscale: true,
        format: StillFormat.webp,
        alpha: true,
        clip: OutputClip.ellipse(),
      ),
      encoder: const PlatformPixelEncoder(),
      outputPath: output,
    );

    expect(
      still.format,
      const PlatformPixelEncoder().formatFor(StillFormat.webp),
    );
    final pixels = await decode(output);
    expect(pixels.size, const MediaDimensions(512, 512));
    expect(at(pixels, 0, 0)[3], 0);
    expect(at(pixels, 511, 511)[3], 0);
    // Red over blue, turned an eighth clockwise: red at the top right.
    expectColor(pixels, 380, 130, red);
    expectColor(pixels, 130, 380, blue);
  });

  test("colours are the formulas', on the device's own GPU", () async {
    const size = MediaDimensions(64, 48);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var index = 0; index < 192; index++) {
      canvas.drawRect(
        ui.Rect.fromLTWH(index % 16 * 4, index ~/ 16 * 4, 4, 4),
        ui.Paint()
          ..isAntiAlias = false
          ..color = ui.Color.fromARGB(
            255,
            index * 73 % 256,
            index * 151 % 256,
            index * 199 % 256,
          ),
      );
    }
    final image = await recorder.endRecording().toImage(64, 48);
    addTearDown(image.dispose);
    Future<PixelImage> still(AdjustPart? adjust) async {
      final result = await EditRender.still(
        source: EditSource.image(image),
        recipe: EditRecipe(source: const RecipeSource(size), adjust: adjust),
        output: const OutputSpec(format: StillFormat.png),
        encoder: const PlatformPixelEncoder(),
        outputPath: '${directory.path}/colours.png',
      );
      return decode(result.path!);
    }

    final untouched = await still(null);
    // Those a video has too: all but grain have no pass of their own, and each
    // is a formula of one pixel.
    for (final tool in {...AdjustSupport.perPixel.tools, AdjustTool.grain}) {
      for (final value in [if (tool.signed) -1.0, 1.0]) {
        final part = AdjustPart(values: {tool: value});
        final actual = await still(part);
        final expected = ToneReference(
          ToneValues.of(part),
          source: size,
        ).apply(untouched);
        var most = 0;
        for (var index = 0; index < actual.rgba.length; index++) {
          final difference = (actual.rgba[index] - expected.rgba[index]).abs();
          if (difference > most) most = difference;
        }
        expect(most, lessThanOrEqualTo(2), reason: '${tool.name} $value');
      }
    }
  });

  test('a photo past the limit comes out at 2560', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xFFFF0000), ui.BlendMode.src)
      ..drawRect(
        const ui.Rect.fromLTWH(2000, 0, 2000, 3000),
        ui.Paint()..color = const ui.Color(0xFF0000FF),
      );
    final large = await recorder.endRecording().toImage(4000, 3000);
    final png = await large.toByteData(format: ui.ImageByteFormat.png);
    large.dispose();
    final source = File('${directory.path}/large.png')
      ..writeAsBytesSync(png!.buffer.asUint8List());
    final output = '${directory.path}/large.jpg';
    final watch = Stopwatch()..start();

    final still = await EditRender.still(
      source: EditSource.file(source.path),
      recipe: EditRecipe(
        source: const RecipeSource(MediaDimensions(4000, 3000)),
      ),
      encoder: const PlatformPixelEncoder(),
      outputPath: output,
    );

    // A number to look at, not a gate: a debug build measures nothing.
    // ignore: avoid_print
    print('4000 x 3000 to 2560: ${watch.elapsedMilliseconds} ms');
    expect(still.size, const MediaDimensions(2560, 1920));
    final pixels = await decode(output);
    expectColor(pixels, 5, 5, red);
    expectColor(pixels, 2550, 1910, blue);
  });
}

// Stored 64 x 32, red left of blue, with the orientation that shows it as
// 32 x 64, red over blue.
final _sidewaysJpeg = base64Decode(
  '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAA'
  'D/2wBDAAIBAQEBAQIBAQECAgICAgQDAgICAgUEBAMEBgUGBgYFBgYGBwkIBgcJBwYGCAsICQoK'
  'CgoKBggLDAsKDAkKCgr/2wBDAQICAgICAgUDAwUKBwYHCgoKCgoKCgoKCgoKCgoKCgoKCgoKCg'
  'oKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgr/wAARCAAgAEADAREAAhEBAxEB/8QAHwAAAQUB'
  'AQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMU'
  'EGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpT'
  'VFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7'
  'i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEB'
  'AQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcR'
  'MiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldY'
  'WVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6ws'
  'PExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD4vr+Uz/fw'
  'KACgAoA+Q6/6qD/mvCgAoAKAPryv+Vc/6UAoAKACgD5Dr/qoP+a8KACgAoA+vK/5Vz/pQCgAoA'
  'KAPkOv+qg/5rwoAKACgD68r/lXP+lAKACgAoA+Q6/6qD/mvCgAoAKAP//Z',
);
