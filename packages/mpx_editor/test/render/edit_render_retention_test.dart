/// A render under a token that outlives it leaves nothing of itself there: a
/// desk keeps one token for its whole life, over every picture it renders.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  test(
    'the pixels of a finished render are let go while its token lives',
    () async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(
        recorder,
      ).drawColor(const ui.Color(0xFF00FF00), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(400, 400);
      picture.dispose();
      addTearDown(image.dispose);
      final encoder = _Watching();
      final token = CancellationToken();

      const renders = 6;
      for (var i = 0; i < renders; i++) {
        await EditRender.still(
          source: EditSource.image(image),
          recipe: EditRecipe(
            source: const RecipeSource(MediaDimensions(400, 400)),
          ),
          encoder: encoder,
          output: const OutputSpec(),
          cancellation: token,
        );
      }
      // Enough garbage for the old generation to be collected.
      for (var i = 0; i < 300 && encoder.held > 1; i++) {
        Uint8List(4 << 20)[0] = 1;
        if (i % 20 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      expect(encoder.pixels, hasLength(renders));
      // The last one may still be on a frame of the stack.
      expect(encoder.held, lessThanOrEqualTo(1));
      expect(token.isCancelled, isFalse);
    },
  );
}

// Holds what it is given weakly.
final class _Watching implements PixelEncoder {
  final List<WeakReference<PixelImage>> pixels = [];

  int get held => pixels.where((pixels) => pixels.target != null).length;

  @override
  Set<StillFormat> get formats => {...StillFormat.values};

  @override
  Future<EncodedPixels> encode(
    PixelImage pixels, {
    required StillFormat format,
    int quality = 87,
    bool alpha = false,
    String? outputPath,
  }) async {
    this.pixels.add(WeakReference(pixels));
    return EncodedPixels(
      format: format,
      size: pixels.size,
      byteSize: 1,
      bytes: Uint8List(1),
    );
  }
}
