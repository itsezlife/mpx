import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'render_fixtures.dart';

/// An encoder whose files grow as real ones do: with the area, and with the
/// quality or, in a PNG, with how many different colours there are.
final class _Sizing implements PixelEncoder {
  _Sizing(this.formats);

  final FakePixelEncoder _fake = FakePixelEncoder();

  @override
  final Set<StillFormat> formats;

  /// Every try: its size in bytes, and whether it went to a file.
  final List<({int bytes, int quality, MediaDimensions size, bool isFile})>
  tries = [];

  /// The last pixels encoded.
  PixelImage get last => _fake.requests.last.pixels;

  void Function()? onEncode;

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    onEncode?.call();
    final area = pixels.size.width * pixels.size.height;
    final colors = Uint32List.sublistView(
      Uint8List.fromList(pixels.rgba),
    ).toSet();
    final bytes = switch (format) {
      StillFormat.png => (area * math.log(colors.length) / math.ln2 / 8).ceil(),
      _ => area * quality ~/ 100,
    };
    await _fake.encode(
      pixels,
      format: format,
      quality: quality,
      alpha: alpha,
      outputPath: outputPath,
    );
    tries.add((
      bytes: bytes,
      quality: quality,
      size: pixels.size,
      isFile: outputPath != null,
    ));
    return EncodedPixels(
      format: format,
      size: pixels.size,
      byteSize: bytes,
      bytes: outputPath == null ? Uint8List(0) : null,
    );
  }
}

const _webp = {StillFormat.png, StillFormat.webp};
const _png = {StillFormat.png};

/// A picture of 80 x 60 with a colour of its own in each pixel, clear at the
/// right quarter's end.
ui.Image _colours() => RenderFixtures.draw(RenderFixtures.size, (canvas) {
  for (var x = 0; x < 80; x++) {
    for (var y = 0; y < 60; y++) {
      canvas.drawRect(
        ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
        ui.Paint()
          ..isAntiAlias = false
          ..color = ui.Color.fromARGB(
            x < 60 ? 255 : 255 - (x - 60) * 12,
            x * 3,
            y * 4,
            (x + y) % 256,
          ),
      );
    }
  }
});

void main() {
  Future<RenderedStill> still(_Sizing encoder, int? maxBytes) {
    final image = _colours();
    addTearDown(image.dispose);
    return EditRender.still(
      source: EditSource.image(image),
      recipe: RenderFixtures.recipe(),
      encoder: encoder,
      output: const OutputSpec(
        maxSide: 80,
        format: StillFormat.webp,
        quality: 100,
        alpha: true,
      ),
      outputPath: '/out/still',
      maxBytes: maxBytes,
    );
  }

  test('without a limit, and within it, nothing gives way', () async {
    final free = _Sizing(_webp);
    expect((await still(free, null)).byteSize, 4800);
    expect(free.tries, hasLength(1));

    final within = _Sizing(_webp);
    expect((await still(within, 4800)).byteSize, 4800);
    expect(within.tries.map((each) => each.quality), [100, 100]);
  });

  test('first the quality, no lower than it must be', () async {
    final encoder = _Sizing(_webp);
    final result = await still(encoder, 3000);
    expect(encoder.tries.last.quality, 62);
    expect(result.byteSize, lessThanOrEqualTo(3000));
    expect(result.size, const MediaDimensions(80, 60));
    expect(encoder.tries.where((each) => each.isFile), hasLength(1));
    expect(encoder.tries, hasLength(lessThan(11)));
  });

  test('then the size', () async {
    final encoder = _Sizing(_webp);
    final result = await still(encoder, 1700);
    expect(result.byteSize, lessThanOrEqualTo(1700));
    expect(result.size.width, inExclusiveRange(63, 80));
    expect(result.size.width / result.size.height, closeTo(4 / 3, 0.03));
    expect(encoder.tries.last.isFile, isTrue);
    expect(encoder.tries.where((each) => each.isFile), hasLength(1));
  });

  test('a PNG has no quality: its colours get coarser, the alpha '
      'stays', () async {
    final whole = _Sizing(_png);
    final full = (await still(whole, null)).byteSize;
    final before = whole.last;

    final encoder = _Sizing(_png);
    final result = await still(encoder, full * 3 ~/ 4);
    expect(result.format, StillFormat.png);
    expect(result.byteSize, lessThanOrEqualTo(full * 3 ~/ 4));
    expect(result.size, const MediaDimensions(80, 60));
    expect(encoder.tries.map((each) => each.quality).toSet(), {100});

    final after = encoder.last;
    for (var at = 0; at < before.rgba.length; at += 4) {
      final alpha = after.rgba[at + 3];
      expect(alpha, before.rgba[at + 3]);
      for (var channel = at; channel < at + 3; channel++) {
        expect(after.rgba[channel], lessThanOrEqualTo(alpha));
        expect(after.rgba[channel], closeTo(before.rgba[channel], 26));
      }
    }
  });

  test('a PNG gets smaller last', () async {
    final encoder = _Sizing(_png);
    final result = await still(encoder, 3200);
    expect(result.byteSize, lessThanOrEqualTo(3200));
    expect(result.size.width, lessThan(80));
  });

  test('past all of it the still fails, and there is no file', () async {
    for (final formats in [_webp, _png]) {
      final encoder = _Sizing(formats);
      await expectLater(
        still(encoder, 20),
        throwsA(
          isA<EditRenderFailed>().having(
            (error) => error.code,
            'code',
            EditRenderFailed.tooLarge,
          ),
        ),
      );
      expect(encoder.tries.where((each) => each.isFile), isEmpty);
    }
  });

  test('cancelled between two tries, there is no file', () async {
    final token = CancellationToken();
    final encoder = _Sizing(_webp)..onEncode = token.cancel;
    final image = _colours();
    addTearDown(image.dispose);
    await expectLater(
      EditRender.still(
        source: EditSource.image(image),
        recipe: RenderFixtures.recipe(),
        encoder: encoder,
        outputPath: '/out/still',
        maxBytes: 10,
        cancellation: token,
      ),
      throwsA(
        isA<EditRenderFailed>().having(
          (error) => error.code,
          'code',
          EditRenderFailed.cancelled,
        ),
      ),
    );
    expect(encoder.tries, hasLength(1));
    expect(encoder.tries.single.isFile, isFalse);
  });
}
