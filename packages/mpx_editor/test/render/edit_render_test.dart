import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'exif_picture.dart';
import 'geometry_cases.dart';
import 'render_fixtures.dart';

Matcher _failsWith(String code) => throwsA(
  isA<EditRenderFailed>().having((error) => error.code, 'code', code),
);

void main() {
  group('a still of each geometry', () {
    for (final entry in geometryCases) {
      test(entry.name, () async {
        final still = await RenderFixtures.still(
          RenderFixtures.recipe(geometry: entry.geometry),
        );

        expect(still.size, entry.size);
        expect(still.quarters, entry.quarters);
        // To the last pixel: no edge of another colour comes in.
        expect(still.corners, isNot(contains('?')));
      });
    }
  });

  test('the wheel turns the picture clockwise under the frame', () async {
    final still = await RenderFixtures.still(
      RenderFixtures.recipe(
        geometry: GeometryPart(
          center: SourcePoint(40, 30),
          size: SourceSize(24, 24),
          angle: EditAngle.degrees(45),
        ),
      ),
    );

    // Up left goes up, up right goes right.
    expect(still.letterAt(12, 2), 'R');
    expect(still.letterAt(21, 12), 'G');
    expect(still.letterAt(12, 21), 'Y');
    expect(still.letterAt(2, 12), 'B');
  });

  test('a whole picture comes out pixel for pixel', () async {
    final noise = RenderFixtures.draw(const MediaDimensions(33, 17), (canvas) {
      for (var x = 0; x < 33; x++) {
        for (var y = 0; y < 17; y++) {
          canvas.drawRect(
            ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
            ui.Paint()
              ..isAntiAlias = false
              ..color = ui.Color.fromARGB(
                255,
                x * 97 % 256,
                y * 53 % 256,
                (x + y) * 31 % 256,
              ),
          );
        }
      }
    });
    addTearDown(noise.dispose);

    final still = await EditRender.still(
      source: EditSource.image(noise),
      recipe: EditRecipe(source: const RecipeSource(MediaDimensions(33, 17))),
      encoder: FakePixelEncoder(),
    );

    expect(
      FakePixelEncoder.decode(still.bytes!).rgba,
      (await PixelImage.read(noise)).rgba,
    );
  });

  test('the output spec: side, upscale, format, quality', () async {
    final encoder = FakePixelEncoder(
      formats: const {StillFormat.jpeg, StillFormat.png},
    );
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);

    final still = await EditRender.still(
      source: EditSource.image(image),
      recipe: RenderFixtures.recipe(),
      output: const OutputSpec(
        maxSide: 160,
        upscale: true,
        format: StillFormat.webp,
        alpha: true,
        quality: 90,
      ),
      encoder: encoder,
      outputPath: '/out/still',
    );

    expect(still.format, StillFormat.png, reason: 'no WebP encoder here');
    expect(still.size, const MediaDimensions(160, 120));
    expect(still.path, '/out/still');
    expect(still.bytes, isNull);
    expect(encoder.requests.single.quality, 90);
    expect(encoder.requests.single.alpha, isTrue);
    expect(
      FakePixelEncoder.decode(encoder.files['/out/still']!).quarters,
      'RG/BY',
    );

    final small = await RenderFixtures.still(
      RenderFixtures.recipe(),
      output: const OutputSpec(maxSide: 40),
    );
    expect(small.size, const MediaDimensions(40, 30));
    expect(small.quarters, 'RG/BY');
  });

  test('a clip cuts the corners after the geometry', () async {
    const alpha = OutputSpec(format: StillFormat.png, alpha: true);
    final square = RenderFixtures.recipe(
      geometry: GeometryPart(
        center: SourcePoint(40, 30),
        size: SourceSize(60, 60),
        quarterTurns: 1,
      ),
    );

    final circle = await RenderFixtures.still(
      square,
      output: alpha.withClip(const OutputClip.ellipse()),
    );
    expect(circle.corners, '--/--');
    expect(circle.quarters, 'BR/YG');
    expect(circle.letterAt(30, 0), isNot('-'), reason: 'touches the side');

    final rounded = await RenderFixtures.still(
      square,
      output: alpha.withClip(const OutputClip.roundedRect(1 / 8)),
    );
    expect(rounded.corners, '--/--');
    expect(rounded.letterAt(8, 0), 'B');
    expect(rounded.letterAt(3, 3), 'B');
  });

  test('what is transparent stays so, or goes over white', () async {
    final half = RenderFixtures.draw(RenderFixtures.size, (canvas) {
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 80, 30),
        ui.Paint()..color = const ui.Color(0xFFFF0000),
      );
    });
    addTearDown(half.dispose);
    Future<PixelImage> still(OutputSpec output) async =>
        FakePixelEncoder.decode(
          (await EditRender.still(
            source: EditSource.image(half),
            recipe: RenderFixtures.recipe(),
            output: output,
            encoder: FakePixelEncoder(),
          )).bytes!,
        );

    expect((await still(const OutputSpec())).quarters, 'RR/WW');
    expect(
      (await still(
        const OutputSpec(format: StillFormat.png, alpha: true),
      )).quarters,
      'RR/--',
    );
  });

  test('a picture stored on its side is edited upright', () async {
    final directory = Directory.systemTemp.createTempSync('mpx_editor_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/sideways.jpg')
      ..writeAsBytesSync(sidewaysJpeg);
    for (final source in [
      EditSource.bytes(sidewaysJpeg),
      EditSource.file(file.path),
    ]) {
      final preview = await EditPreview.load(source, maxSide: 1000);
      addTearDown(preview.dispose);
      expect(preview.sourceSize, const MediaDimensions(32, 64));

      // The upper half alone: all red.
      final still = await EditRender.still(
        source: source,
        recipe: EditRecipe(
          source: RecipeSource(preview.sourceSize),
          geometry: GeometryPart(
            center: SourcePoint(16, 16),
            size: SourceSize(32, 32),
          ),
        ),
        output: const OutputSpec(maxSide: 16),
        encoder: FakePixelEncoder(),
      );
      final pixels = FakePixelEncoder.decode(still.bytes!);
      expect(pixels.size, const MediaDimensions(16, 16));
      for (final (x, y) in [(2, 2), (13, 2), (2, 13), (13, 13)]) {
        expect(pixels.at(x, y)[0], greaterThan(240), reason: '$source $x,$y');
        expect(pixels.at(x, y)[2], lessThan(15), reason: '$source $x,$y');
      }
    }
  });

  test('a recipe fits a reduced copy of its source', () async {
    final reduced = RenderFixtures.quarters(scale: 0.5);
    addTearDown(reduced.dispose);

    final still = await EditRender.still(
      source: EditSource.image(reduced),
      recipe: RenderFixtures.recipe(
        geometry: GeometryPart(
          center: SourcePoint(60, 30),
          size: SourceSize(40, 60),
        ),
      ),
      encoder: FakePixelEncoder(),
    );

    expect(still.size, const MediaDimensions(40, 60));
    expect(FakePixelEncoder.decode(still.bytes!).quarters, 'GG/YY');
  });

  test('progress grows to the end', () async {
    final image = RenderFixtures.quarters();
    addTearDown(image.dispose);
    final progress = <double>[];

    await EditRender.still(
      source: EditSource.image(image),
      recipe: RenderFixtures.recipe(),
      encoder: FakePixelEncoder(),
      onProgress: progress.add,
    );

    expect(progress, hasLength(greaterThan(2)));
    expect(progress, orderedEquals([...progress]..sort()));
    expect(progress.last, 1);
  });

  group('a render fails typed:', () {
    test('no picture', () async {
      for (final source in [
        EditSource.bytes(Uint8List.fromList([1, 2, 3])),
        const EditSource.file('/nowhere/at/all.jpg'),
      ]) {
        final encoder = FakePixelEncoder();
        await expectLater(
          EditRender.still(
            source: source,
            recipe: RenderFixtures.recipe(),
            encoder: encoder,
          ),
          _failsWith(EditRenderFailed.unreadableSource),
        );
        expect(encoder.requests, isEmpty);
      }
    });

    test('the encoder\'s own failure comes through', () async {
      final image = RenderFixtures.quarters();
      addTearDown(image.dispose);
      await expectLater(
        EditRender.still(
          source: EditSource.image(image),
          recipe: RenderFixtures.recipe(),
          encoder: FakePixelEncoder()
            ..failure = const PixelEncodeFailed(PixelEncodeFailed.unwritable),
        ),
        throwsA(isA<PixelEncodeFailed>()),
      );
    });

    test('cancelled, before and while it draws', () async {
      final image = RenderFixtures.quarters();
      addTearDown(image.dispose);
      final encoder = FakePixelEncoder();
      Future<void> render(
        CancellationToken token, [
        void Function(double)? onProgress,
      ]) => EditRender.still(
        source: EditSource.image(image),
        recipe: RenderFixtures.recipe(),
        encoder: encoder,
        cancellation: token,
        onProgress: onProgress,
      );

      await expectLater(
        render(CancellationToken()..cancel()),
        _failsWith(EditRenderFailed.cancelled),
      );
      for (final at in [0.3, 0.5, 0.6, 0.7]) {
        final token = CancellationToken();
        final outcome = render(token, (fraction) {
          if (fraction >= at) token.cancel();
        });
        if (at == 0.7) {
          await outcome;
        } else {
          await expectLater(outcome, _failsWith(EditRenderFailed.cancelled));
        }
      }
      expect(encoder.requests, hasLength(1), reason: 'the one that had begun');
    });
  });
}
