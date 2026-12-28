import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/src/transcode/transcode_plan_encoder.dart';
import 'package:mpx_core/mpx_core.dart';

const _size = MediaDimensions(1920, 1080);
const _length = Duration(seconds: 10);

SourceVideo _source({
  MediaDimensions size = _size,
  SourceCodec codec = SourceCodec.h264,
  int? bitrate = 5000000,
  double? frameRate = 30,
  bool hasAudio = true,
  bool isEncodable = true,
}) => SourceVideo(
  dimensions: size,
  duration: _length,
  codec: codec,
  videoBitrate: bitrate,
  frameRate: frameRate,
  hasAudio: hasAudio,
  isEncodable: isEncodable,
);

PreparationEdits _edits({
  MediaDimensions size = _size,
  GeometryPart? geometry,
  AdjustPart? adjust,
  CutoutPart? cutout,
  EntitiesPart? entities,
  VideoPart? video,
  CompressionPreset? step,
  bool overlay = false,
}) => PreparationEdits(
  recipe: EditRecipe(
    source: RecipeSource(size),
    geometry: geometry,
    adjust: adjust,
    cutout: cutout,
    entities: entities,
    video: video,
  ),
  settings: ExportSettings(videoStep: step),
  overlay: overlay ? RecipeAssetId('over.png') : null,
  directory: '/edits',
);

GeometryPart get _full => GeometryPart.full(_size);
GeometryPart get _turned => _full.copyWith(quarterTurns: 1);
VideoTrim get _trim =>
    VideoTrim(const Duration(seconds: 2), const Duration(seconds: 5));
final _endTrim = VideoTrim(Duration.zero, const Duration(seconds: 4));

void main() {
  group('an excerpt', () {
    final range = VideoTrim(
      const Duration(seconds: 2),
      const Duration(seconds: 4),
    );

    test('is the whole\'s plan but for its length', () {
      for (final (source, edits) in [
        (_source(), _edits(step: CompressionPreset.low)),
        (_source(), _edits(step: CompressionPreset.high, geometry: _turned)),
        (
          _source(),
          _edits(video: VideoPart(trim: _trim, muted: true), overlay: true),
        ),
        (_source(frameRate: 120), _edits(geometry: _turned)),
      ]) {
        final whole = TranscodePlan.of(source, edits: edits);
        final part = TranscodePlan.of(source, edits: edits, excerpt: range);
        expect(part.compression, whole.compression);
        expect(part.muted, isTrue, reason: 'it is there to be seen');
        expect(part.geometry, whole.geometry);
        expect(part.overlayPath, whole.overlayPath);
        expect(part.trim, range);
        expect(part.duration, const Duration(seconds: 2));
        expect(part.frameRate, whole.frameRate ?? source.frameRate);
      }
    });

    test('always has a rate, the source\'s where the whole keeps it', () {
      double? rateOf(double? rate) => TranscodePlan.of(
        _source(frameRate: rate),
        edits: _edits(step: CompressionPreset.low),
        excerpt: range,
      ).frameRate;
      expect(rateOf(120), 120);
      expect(rateOf(null), 25);
    });

    test('ends with the source, and may be all of it', () {
      TranscodePlan of(int start, int end) => TranscodePlan.of(
        _source(),
        edits: _edits(step: CompressionPreset.low),
        excerpt: VideoTrim(Duration(seconds: start), Duration(seconds: end)),
      );
      expect(of(8, 20).trim!.end, _length);
      expect(of(0, 20).trim, VideoTrim(Duration.zero, _length));
      expect(() => of(10, 20), throwsA(isA<CaptureFailed>()));
    });

    test('is not made of what is copied', () {
      expect(
        () => TranscodePlan.of(_source(), edits: _edits(), excerpt: range),
        throwsA(
          isA<CaptureFailed>().having(
            (error) => error.code,
            'code',
            TranscodePlan.noExcerpt,
          ),
        ),
      );
    });
  });

  test('without edits the plan is the preset applied to the source', () {
    final source = _source();
    for (final preset in CompressionPreset.values) {
      final plan = TranscodePlan.of(source, preset: preset);
      expect(plan.compression, preset.planFor(source));
      expect(plan.duration, _length);
      expect(plan.isEdited, isFalse);
      expect(plan.frameRate, isNull);
    }
  });

  group('samples are copied when no pixel changes and no start is cut', () {
    final fits = _source();
    const top = CompressionPreset.veryHigh;
    final rows =
        <String, (SourceVideo, CompressionPreset?, PreparationEdits, bool)>{
          'trim of the end': (
            fits,
            top,
            _edits(video: VideoPart(trim: _endTrim)),
            true,
          ),
          'trim of the start': (
            fits,
            top,
            _edits(video: VideoPart(trim: _trim)),
            false,
          ),
          'trim of the start, no step': (
            fits,
            null,
            _edits(video: VideoPart(trim: _trim)),
            false,
          ),
          'mute': (
            fits,
            top,
            _edits(video: const VideoPart(muted: true)),
            true,
          ),
          'trim, no step': (
            fits,
            null,
            _edits(video: VideoPart(trim: _endTrim)),
            true,
          ),
          'trim, no step, unknown bitrate': (
            _source(bitrate: null),
            null,
            _edits(video: VideoPart(trim: _endTrim)),
            true,
          ),
          'trim, unknown bitrate': (
            _source(bitrate: null),
            top,
            _edits(video: VideoPart(trim: _endTrim)),
            false,
          ),
          'trim, too heavy for the step': (
            _source(bitrate: 9000000),
            top,
            _edits(video: VideoPart(trim: _endTrim)),
            false,
          ),
          'trim, too large for the step': (
            fits,
            CompressionPreset.high,
            _edits(video: VideoPart(trim: _endTrim)),
            false,
          ),
          'trim, another codec': (
            _source(codec: SourceCodec.hevc),
            null,
            _edits(video: VideoPart(trim: _endTrim)),
            false,
          ),
          'mirror': (
            fits,
            null,
            _edits(geometry: _full.copyWith(mirrored: true)),
            false,
          ),
          'overlay': (fits, null, _edits(overlay: true), false),
          'colour changes': (
            fits,
            null,
            _edits(adjust: AdjustPart(values: const {AdjustTool.fade: 0.4})),
            false,
          ),
        };
    for (final MapEntry(key: name, value: (source, preset, edits, copied))
        in rows.entries) {
      test(name, () {
        final plan = TranscodePlan.of(source, preset: preset, edits: edits);
        expect(plan.compression.passthrough, copied);
        expect(plan.isEdited, isTrue);
        expect(plan.frameRate, copied ? isNull : 30);
      });
    }
  });

  group('the size', () {
    final cropped = GeometryPart(
      center: SourcePoint(960, 540),
      size: SourceSize(801, 601),
    );

    test('is the kept rectangle, even, turned with the quarter turns', () {
      MediaDimensions sizeOf(
        GeometryPart geometry, [
        CompressionPreset? step,
      ]) => TranscodePlan.of(
        _source(),
        preset: step,
        edits: _edits(geometry: geometry),
      ).compression.size;

      expect(sizeOf(cropped), const MediaDimensions(800, 600));
      expect(
        sizeOf(cropped.copyWith(quarterTurns: 1)),
        const MediaDimensions(600, 800),
      );
      expect(
        sizeOf(cropped.copyWith(quarterTurns: 2)),
        const MediaDimensions(800, 600),
      );
      expect(
        sizeOf(cropped, CompressionPreset.veryHigh),
        const MediaDimensions(800, 600),
        reason: 'never scaled up',
      );
      expect(
        sizeOf(_full.copyWith(quarterTurns: 3), CompressionPreset.high),
        const MediaDimensions(720, 1280),
      );
    });

    test('takes the step chosen in the editor before the preset', () {
      final plan = TranscodePlan.of(
        _source(),
        preset: CompressionPreset.high,
        edits: _edits(
          geometry: _full.copyWith(mirrored: true),
          step: CompressionPreset.low,
        ),
      );
      expect(plan.compression.size, const MediaDimensions(640, 360));
      expect(plan.compression.videoBitrate, 700000);
    });

    test('with no step keeps the bitrate of the source', () {
      final plan = TranscodePlan.of(
        _source(bitrate: 20000000),
        edits: _edits(geometry: cropped),
      );
      expect(plan.compression.videoBitrate, 20000000);
    });
  });

  test('the geometry is in the pixels of the probed source', () {
    final plan = TranscodePlan.of(
      _source(),
      edits: _edits(
        size: const MediaDimensions(960, 540),
        geometry: GeometryPart(
          center: SourcePoint(300, 200),
          size: SourceSize(400, 300),
          quarterTurns: 1,
        ),
      ),
    );
    expect(plan.geometry!.center, SourcePoint(600, 400));
    expect(plan.geometry!.size, SourceSize(800, 600));
    expect(plan.compression.size, const MediaDimensions(600, 800));
  });

  group('time and sound', () {
    test('a trim is held to the probed length', () {
      final plan = TranscodePlan.of(
        _source(),
        edits: _edits(
          video: VideoPart(
            trim: VideoTrim(
              const Duration(seconds: 8),
              const Duration(seconds: 12),
            ),
          ),
        ),
      );
      expect(plan.trim, VideoTrim(const Duration(seconds: 8), _length));
      expect(plan.duration, const Duration(seconds: 2));
    });

    test('a trim of the whole video is none', () {
      final plan = TranscodePlan.of(
        _source(),
        edits: _edits(
          video: VideoPart(
            trim: VideoTrim(Duration.zero, const Duration(seconds: 11)),
          ),
        ),
      );
      expect(plan.isEdited, isFalse);
    });

    test('muting a silent video changes nothing', () {
      final plan = TranscodePlan.of(
        _source(hasAudio: false),
        edits: _edits(video: const VideoPart(muted: true)),
      );
      expect(plan.isEdited, isFalse);
    });

    test('frames are held to 59 a second, 25 when unknown', () {
      for (final (rate, expected) in [
        (24.0, 24.0),
        (60.0, 59.0),
        (240.0, 59.0),
        (null, 25.0),
      ]) {
        final plan = TranscodePlan.of(
          _source(frameRate: rate),
          edits: _edits(geometry: _full.copyWith(mirrored: true)),
        );
        expect(plan.frameRate, expected, reason: '$rate');
      }
    });
  });

  test('the cover and the avatar still are not part of the video', () {
    final plan = TranscodePlan.of(
      _source(),
      edits: _edits(
        video: const VideoPart(
          cover: VideoCover.frame(Duration(seconds: 1)),
          avatarStart: Duration(seconds: 2),
        ),
      ),
    );
    expect(plan.isEdited, isFalse);
  });

  test('colour changes are the plan\'s tone, and an edit of their own', () {
    final adjust = AdjustPart(
      values: const {AdjustTool.exposure: 0.4},
      curves: ToneCurves(blue: ToneCurve(const [0, 0.4, 0.5, 0.75, 1])),
    );
    final plan = TranscodePlan.of(_source(), edits: _edits(adjust: adjust));
    expect(plan.isEdited, isTrue);
    expect(plan.tone, VideoTone.of(adjust));
    expect(plan.geometry, isNull);
    expect(plan.frameRate, isNotNull);
    expect(
      plan,
      isNot(
        TranscodePlan.of(
          _source(),
          edits: _edits(adjust: adjust.withCurves(ToneCurves.linear)),
        ),
      ),
    );
  });

  group('what moves', () {
    final host = EditEntity$Host(
      id: const EntityId('1'),
      placement: EntityPlacement(center: SourcePoint(10, 10)),
      content: const HostContentKey('sticker'),
      hint: HostContentHint.values.first,
      baseSize: SourceSize(100, 100),
      animated: true,
    );
    final overlays = [
      MovingOverlay(
        loop: RecipeAssetId('duck.mpxf'),
        period: const Duration(milliseconds: 2017),
        frameRate: 30,
        center: SourcePoint(100, 50),
        size: SourceSize(120, 90),
        angle: EditAngle.degrees(30),
        mirrored: true,
      ),
      MovingOverlay(
        loop: RecipeAssetId('duck.mpxf'),
        period: const Duration(milliseconds: 2017),
        frameRate: 30,
        center: SourcePoint(400, 300),
        size: SourceSize(60, 45),
      ),
    ];
    PreparationEdits edits({
      EditMotion? motion,
      AdjustPart? adjust,
      GeometryPart? geometry,
      RecipeAssetId? overlay,
    }) => PreparationEdits(
      recipe: EditRecipe(
        source: const RecipeSource(MediaDimensions(960, 540)),
        entities: EntitiesPart([host]),
        adjust: adjust,
        geometry: geometry,
      ),
      motion: motion,
      overlay: overlay,
      directory: '/edits',
    );

    test('lies between the images, in the pixels of the probed source', () {
      final plan = TranscodePlan.of(
        _source(),
        edits: edits(
          overlay: RecipeAssetId('below.png'),
          motion: EditMotion(
            overlays: overlays,
            above: RecipeAssetId('above.png'),
          ),
        ),
      );
      expect(plan.isEdited, isTrue);
      expect(plan.compression.passthrough, isFalse);
      expect(plan.frameRate, 30);
      final excerpt = TranscodePlan.of(
        _source(),
        edits: edits(
          overlay: RecipeAssetId('below.png'),
          motion: EditMotion(
            overlays: overlays,
            above: RecipeAssetId('above.png'),
          ),
        ),
        excerpt: VideoTrim(Duration.zero, const Duration(seconds: 1)),
      );
      expect(excerpt.moving, plan.moving);
      expect(excerpt.overlayAbovePath, plan.overlayAbovePath);
      expect(plan.overlayPath, '/edits/below.png');
      expect(plan.overlayAbovePath, '/edits/above.png');
      expect(plan.picturePath, isNull);
      expect(plan.moving, [
        TranscodeOverlay(
          path: '/edits/duck.mpxf',
          period: const Duration(milliseconds: 2017),
          frameRate: 30,
          center: SourcePoint(200, 100),
          size: SourceSize(240, 180),
          angle: EditAngle.degrees(30),
          mirrored: true,
        ),
        TranscodeOverlay(
          path: '/edits/duck.mpxf',
          period: const Duration(milliseconds: 2017),
          frameRate: 30,
          center: SourcePoint(800, 600),
          size: SourceSize(120, 90),
          angle: EditAngle.zero,
          mirrored: false,
        ),
      ]);
      expect(
        plan,
        isNot(
          TranscodePlan.of(
            _source(),
            edits: edits(
              overlay: RecipeAssetId('below.png'),
              motion: EditMotion(overlays: overlays),
            ),
          ),
        ),
      );
    });

    test('is a still where the edits have it in an image', () {
      final plan = TranscodePlan.of(
        _source(),
        edits: edits(overlay: RecipeAssetId('all.png')),
      );
      expect(plan.overlayPath, '/edits/all.png');
      expect(plan.moving, isEmpty);
    });

    test('goes on in an excerpt where the whole has it', () {
      final edits = PreparationEdits(
        recipe: EditRecipe(
          source: const RecipeSource(MediaDimensions(960, 540)),
          video: VideoPart(
            trim: VideoTrim(
              const Duration(seconds: 1),
              const Duration(seconds: 5),
            ),
          ),
        ),
        motion: EditMotion(
          overlays: overlays,
          above: RecipeAssetId('above.png'),
        ),
        directory: '/edits',
      );
      Duration offsetOf(int startMs) => TranscodePlan.of(
        _source(),
        edits: edits,
        excerpt: VideoTrim(
          Duration(milliseconds: startMs),
          const Duration(seconds: 5),
        ),
      ).movingOffset;
      expect(offsetOf(1000), Duration.zero);
      expect(offsetOf(2715), const Duration(milliseconds: 1715));

      final whole = TranscodePlan.of(_source(), edits: edits);
      final part = TranscodePlan.of(
        _source(),
        edits: edits,
        excerpt: VideoTrim(
          const Duration(seconds: 2),
          const Duration(seconds: 5),
        ),
      );
      expect(whole.movingOffset, Duration.zero);
      expect(part.moving, whole.moving);
      expect(part.overlayAbovePath, whole.overlayAbovePath);
      expect(
        const TranscodePlanEncoder().convert(whole),
        isNot(contains('movingOffsetUs')),
      );
      expect(
        const TranscodePlanEncoder().convert(part),
        containsPair('movingOffsetUs', 1000000),
      );
    });

    test('goes on in an excerpt of a photo, which has no range', () {
      final motion = EditMotion(
        overlays: overlays,
        picture: MotionPicture(
          file: RecipeAssetId('photo.png'),
          size: const MediaDimensions(1920, 1080),
          duration: const Duration(seconds: 3),
        ),
      );
      final part = TranscodePlan.of(
        motion.picture!.video,
        edits: edits(motion: motion),
        excerpt: VideoTrim(
          const Duration(seconds: 1),
          const Duration(seconds: 2),
        ),
      );
      expect(part.picturePath, '/edits/photo.png');
      expect(part.trim, isNull);
      expect(part.duration, const Duration(seconds: 1));
      expect(part.movingOffset, const Duration(seconds: 1));
    });

    test('makes a silent video of a photo, coloured already', () {
      final motion = EditMotion(
        overlays: overlays,
        picture: MotionPicture(
          file: RecipeAssetId('photo.png'),
          size: const MediaDimensions(1920, 1080),
          duration: const Duration(seconds: 3),
        ),
      );
      final plan = TranscodePlan.of(
        motion.picture!.video,
        edits: edits(
          motion: motion,
          // A tool no video has: the picture has it.
          adjust: AdjustPart(values: const {AdjustTool.enhance: 0.4}),
          geometry: GeometryPart(
            center: SourcePoint(480, 270),
            size: SourceSize(400, 400),
          ),
        ),
      );
      expect(plan.picturePath, '/edits/photo.png');
      expect(plan.tone, isNull);
      expect(plan.overlayPath, isNull);
      expect(plan.duration, const Duration(seconds: 3));
      expect(plan.frameRate, 30);
      expect(plan.geometry!.size, SourceSize(800, 800));
      expect(plan.moving.first.center, SourcePoint(200, 100));
      expect(plan.compression.size, const MediaDimensions(800, 800));
      expect(plan.compression.passthrough, isFalse);
      expect(
        plan.compression.videoBitrate,
        CompressionPreset.side854.videoBitrateFor(plan.compression.size),
      );
    });
  });

  group('a source this device cannot encode', () {
    final source = _source(isEncodable: false);
    final isUnsupported = throwsA(
      isA<CaptureFailed>().having(
        (error) => error.code,
        'code',
        PreparationFailed.unsupported,
      ),
    );

    test('is refused where its frames would be encoded', () {
      expect(
        () => TranscodePlan.of(source, edits: _edits(geometry: _turned)),
        isUnsupported,
      );
      expect(
        () => TranscodePlan.of(source, preset: CompressionPreset.low),
        isUnsupported,
      );
    });

    test('goes where its samples are copied', () {
      final edits = _edits(video: VideoPart(trim: _endTrim, muted: true));
      final plan = TranscodePlan.of(source, edits: edits);
      expect(plan.compression.passthrough, isTrue);
      expect(plan.duration, const Duration(seconds: 4));
    });
  });

  group('refuses what no video export draws:', () {
    final rows = <String, PreparationEdits>{
      for (final tool in AdjustTool.values)
        if (!VideoTone.support.tools.contains(tool))
          'a colour tool for stills (${tool.name})': _edits(
            adjust: AdjustPart(values: {AdjustTool.exposure: 0.4, tool: 0.4}),
          ),
      // By name, whatever the support says: it must not be lost unseen.
      'a colour tool for stills (enhance alone)': _edits(
        adjust: AdjustPart(values: const {AdjustTool.enhance: 0.4}),
      ),
      'a colour tool for stills (blur)': _edits(
        adjust: AdjustPart(
          blur: RegionalBlur(
            shape: RegionalBlurShape.radial,
            size: 0.35,
            falloff: 0.15,
            angle: EditAngle.zero,
            intensity: 0.5,
          ),
        ),
      ),
    };
    for (final MapEntry(key: name, value: edits) in rows.entries) {
      test(name, () {
        expect(
          () => TranscodePlan.of(_source(), edits: edits),
          throwsA(
            isA<CaptureFailed>()
                .having(
                  (error) => error.code,
                  'code',
                  PreparationFailed.unsupportedEdits,
                )
                .having(
                  (error) => error.message,
                  'message',
                  contains(name.split(' (').first),
                ),
          ),
        );
      });
    }
  });
}
