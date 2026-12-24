import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/src/transcode/transcode_plan_encoder.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  const source = SourceVideo(
    dimensions: MediaDimensions(1920, 1080),
    duration: Duration(seconds: 10),
    codec: SourceCodec.h264,
    videoBitrate: 5000000,
    frameRate: 30,
  );

  test('a plan without edits holds only the base keys', () {
    final plan = TranscodePlan.of(source, preset: CompressionPreset.low);
    expect(const TranscodePlanEncoder().convert(plan), {
      'width': 640,
      'height': 360,
      'videoBitrate': 700000,
      'audioBitrate': 32000,
      'audioChannels': 1,
      'passthrough': false,
      'durationUs': 10000000,
      'edited': false,
    });
  });

  test('a copied trim names the range and the sound, no frame key', () {
    final plan = TranscodePlan.of(
      source,
      edits: PreparationEdits(
        recipe: EditRecipe(
          source: const RecipeSource(MediaDimensions(1920, 1080)),
          video: VideoPart(
            trim: VideoTrim(Duration.zero, const Duration(seconds: 4)),
            muted: true,
          ),
        ),
        directory: '/edits',
      ),
    );
    expect(const TranscodePlanEncoder().convert(plan), {
      'width': 1920,
      'height': 1080,
      'videoBitrate': 5000000,
      'audioBitrate': 64000,
      'audioChannels': 2,
      'passthrough': true,
      'durationUs': 4000000,
      'edited': true,
      'startUs': 0,
      'endUs': 4000000,
      'muted': true,
    });
  });

  test('a drawn plan names the geometry, the overlay and the frame rate', () {
    final plan = TranscodePlan.of(
      source,
      preset: CompressionPreset.veryHigh,
      edits: PreparationEdits(
        recipe: EditRecipe(
          source: const RecipeSource(MediaDimensions(1920, 1080)),
          geometry: GeometryPart(
            center: SourcePoint(900, 500),
            size: SourceSize(800, 600),
            angle: EditAngle.degrees(12.5),
            quarterTurns: 3,
            mirrored: true,
          ),
        ),
        overlay: RecipeAssetId('over.png'),
        directory: '/edits',
      ),
    );
    expect(const TranscodePlanEncoder().convert(plan), {
      'width': 600,
      'height': 800,
      'videoBitrate': 5000000,
      'audioBitrate': 64000,
      'audioChannels': 2,
      'passthrough': false,
      'durationUs': 10000000,
      'edited': true,
      'overlay': '/edits/over.png',
      'cropCenterX': 900.0,
      'cropCenterY': 500.0,
      'cropWidth': 800.0,
      'cropHeight': 600.0,
      'cropAngle': 12.5,
      'quarterTurns': 3,
      'mirrored': true,
      'frameRate': 30.0,
    });
  });

  test('a plan with colour changes names the numbers and the curves', () {
    final adjust = AdjustPart(values: const {AdjustTool.vignette: 0.5});
    Map<String, Object?> wire(AdjustPart adjust) =>
        const TranscodePlanEncoder().convert(
          TranscodePlan.of(
            source,
            edits: PreparationEdits(
              recipe: EditRecipe(
                source: const RecipeSource(MediaDimensions(1920, 1080)),
                adjust: adjust,
              ),
              directory: '/edits',
            ),
          ),
        );

    final plain = wire(adjust);
    expect(plain['edited'], isTrue);
    expect(plain['passthrough'], isFalse);
    expect(plain['tone'], isA<Float64List>());
    expect(plain['tone'], [
      1, 1, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.5, //
    ]);
    expect(plain, isNot(contains('toneCurves')));
    expect(plain, isNot(contains('cropWidth')));

    final curved = wire(
      adjust.withCurves(
        ToneCurves(all: ToneCurve(const [0.1, 0.25, 0.5, 0.75, 1])),
      ),
    );
    expect(curved['toneCurves'], isA<Uint8List>());
    expect(curved['toneCurves'], hasLength(2048));
  });
}
