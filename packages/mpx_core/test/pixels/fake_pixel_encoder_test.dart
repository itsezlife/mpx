import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

PixelImage _dot() => PixelImage(
  size: const MediaDimensions(1, 1),
  rgba: Uint8List.fromList([1, 2, 3, 255]),
);

void main() {
  for (final formats in const [
    {StillFormat.jpeg, StillFormat.png, StillFormat.webp},
    {StillFormat.jpeg, StillFormat.png},
  ]) {
    group('writing ${formats.length} formats', () {
      PixelEncoderContract.run(() {
        final fake = FakePixelEncoder(formats: formats);
        return PixelEncoderHarness(
          encoder: fake,
          outputPath: '/out/still',
          readFile: (path) => fake.files[path],
          decode: (bytes) async => FakePixelEncoder.decode(bytes),
        );
      });
    });
  }

  group('FakePixelEncoder', () {
    test('records what it was asked', () async {
      final fake = FakePixelEncoder();
      final pixels = _dot();

      await fake.encode(
        pixels,
        format: StillFormat.webp,
        quality: 90,
        alpha: true,
        outputPath: '/out/a.webp',
      );

      expect(fake.requests.single, (
        pixels: pixels,
        format: StillFormat.webp,
        quality: 90,
        alpha: true,
        outputPath: '/out/a.webp',
      ));
    });

    test('holds answers and fails as told', () async {
      final fake = FakePixelEncoder()..hold = true;
      var answered = false;
      final held = fake
          .encode(_dot(), format: StillFormat.png)
          .whenComplete(() => answered = true);
      await pumpEventQueue();
      expect(answered, isFalse);
      fake.answerHeld();
      await held;

      fake
        ..hold = false
        ..failure = const PixelEncodeFailed('noSpace');
      await expectLater(
        fake.encode(_dot(), format: StillFormat.png, outputPath: '/a'),
        throwsA(same(fake.failure)),
      );
      expect(fake.files, isEmpty);
    });
  });

  test('the contract reads real files with the engine', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0x800000FF), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 1);
    picture.dispose();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    final read = await PixelEncoderHarness(
      encoder: FakePixelEncoder(),
    ).decode(png!.buffer.asUint8List());

    expect(read.size, const MediaDimensions(2, 1));
    expect(read.rgba, [0, 0, 128, 128, 0, 0, 128, 128]);
  });

  group('PixelImage', () {
    test('refuses pixels that are not of its size', () {
      expect(
        () => PixelImage(size: const MediaDimensions(2, 1), rgba: Uint8List(4)),
        throwsArgumentError,
      );
    });

    test('reads an image back premultiplied', () async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawRect(
          const ui.Rect.fromLTWH(0, 0, 1, 1),
          ui.Paint()..color = const ui.Color(0xFFFF0000),
        )
        ..drawRect(
          const ui.Rect.fromLTWH(1, 0, 1, 1),
          ui.Paint()..color = const ui.Color(0x800000FF),
        );
      final picture = recorder.endRecording();
      final image = await picture.toImage(3, 1);
      picture.dispose();

      final reading = PixelImage.read(image);
      image.dispose();
      final pixels = await reading;

      expect(pixels.size, const MediaDimensions(3, 1));
      expect(pixels.rgba, [255, 0, 0, 255, 0, 0, 128, 128, 0, 0, 0, 0]);
    });
  });
}
