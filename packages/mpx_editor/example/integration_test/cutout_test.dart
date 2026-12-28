import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/drawn_photo.dart';
import 'package:mpx_segmentation/mpx_segmentation.dart';

/// The cutout with the device's own model and its own encoder: what the
/// package's tests hold with fakes.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('a ball cut out is a sticker within its bytes', () async {
    final segmenter = PlatformSubjectSegmenter();
    addTearDown(segmenter.dispose);
    final photo = await DrawnPhoto.objects();
    addTearDown(photo.dispose);
    const scenario = EditScenario.sticker;
    final files = EditFiles.memory();
    final session = EditSession(
      item: EditItem.photo(EditSource.image(photo)),
      brief: EditBrief(
        tools: const {EditTool.cutout},
        output: scenario.output,
        maxBytes: scenario.limits.maxBytes,
      ),
      files: files,
      encoder: const PlatformPixelEncoder(),
    );
    addTearDown(session.dispose);
    await session.loaded;
    final cutout = session.cutout..look(segmenter);
    session.enter(EditTool.cutout);

    for (var i = 0; i < 200 && cutout.value.offer is! CutoutOffer$Ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (cutout.value.offer is CutoutOffer$None) break;
    }
    debugPrint('This device: ${cutout.value.offer}');
    if (cutout.value.offer is! CutoutOffer$Ready) {
      return markTestSkipped('no model on this device');
    }

    // The picture on a canvas of its own size.
    const size = DrawnPhoto.size;
    cutout
      ..viewChanged(
        CanvasView(
          size: size,
          area: ui.Offset.zero & size,
          result: ui.Offset.zero & size,
          matrix: Float64List(16)
            ..[0] = 1
            ..[5] = 1
            ..[10] = 1
            ..[15] = 1,
        ),
      )
      ..startPick();
    final (centre, radius) = DrawnPhoto.balls.first;
    cutout
      ..pointerDown(CanvasPointer(1, centre))
      ..pointerUp(CanvasPointer(1, centre))
      ..advance(const Duration(seconds: 1));
    for (var i = 0; i < 200 && !cutout.value.isReady; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(cutout.value.isCut, isTrue);
    cutout.toggleOutline();

    session
      ..acceptTool()
      ..done();
    final result = (await session.result)!;
    final still = result.still!;
    debugPrint('$still');
    expect(still.byteSize, lessThanOrEqualTo(scenario.limits.maxBytes!));
    final loaded = await files.sourceOf(result.stillFile!).load((size) => size);
    final pixels = await PixelImage.read(loaded.image);
    loaded.image.dispose();
    final scale = pixels.size.width / size.width;
    int alphaAt(ui.Offset place) =>
        pixels.rgba[((place.dy * scale).floor() * pixels.size.width +
                    (place.dx * scale).floor()) *
                4 +
            3];
    expect(alphaAt(centre), 255);
    expect(alphaAt(centre + ui.Offset(radius * 0.95, 0)), 255);
    expect(alphaAt(centre + ui.Offset(radius * 1.2, 0)), 0);
    expect(alphaAt(DrawnPhoto.balls.last.$1), 0);
  });
}
