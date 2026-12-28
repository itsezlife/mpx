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

  test('what moves is a list of its own, between the images', () {
    Map<String, Object?> wire({MotionPicture? picture}) =>
        const TranscodePlanEncoder().convert(
          TranscodePlan.of(
            picture?.video ?? source,
            edits: PreparationEdits(
              recipe: EditRecipe(
                source: const RecipeSource(MediaDimensions(1920, 1080)),
              ),
              motion: EditMotion(
                overlays: [
                  MovingOverlay(
                    loop: RecipeAssetId('duck.mpxf'),
                    period: const Duration(milliseconds: 2017),
                    frameRate: 30,
                    center: SourcePoint(100, 50),
                    size: SourceSize(120, 90),
                    angle: EditAngle.degrees(-30),
                    mirrored: true,
                  ),
                ],
                above: RecipeAssetId('above.png'),
                picture: picture,
              ),
              directory: '/edits',
            ),
          ),
        );

    final moving = [
      {
        'path': '/edits/duck.mpxf',
        'periodUs': 2017000,
        'frameRate': 30,
        'centerX': 100.0,
        'centerY': 50.0,
        'width': 120.0,
        'height': 90.0,
        'angle': -30.0,
        'mirrored': true,
      },
    ];
    final video = wire();
    expect(video['edited'], isTrue);
    expect(video['moving'], moving);
    expect(video['overlayAbove'], '/edits/above.png');
    expect(video, isNot(contains('picture')));
    expect(video, isNot(contains('overlay')));

    expect(
      wire(
        picture: MotionPicture(
          file: RecipeAssetId('photo.png'),
          size: const MediaDimensions(1920, 1080),
          duration: const Duration(seconds: 3),
        ),
      ),
      {
        'width': 854,
        'height': 480,
        'videoBitrate': CompressionPreset.side854.videoBitrateFor(
          const MediaDimensions(854, 480),
        ),
        'audioBitrate': CompressionPreset.side854.audioBitrate,
        'audioChannels': CompressionPreset.side854.audioChannels,
        'passthrough': false,
        'durationUs': 3000000,
        'edited': true,
        'moving': moving,
        'overlayAbove': '/edits/above.png',
        'picture': '/edits/photo.png',
        'frameRate': 30.0,
      },
    );
  });
}
