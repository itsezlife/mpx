import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';

const _hd = MediaDimensions(1920, 1080);
const _length = Duration(seconds: 10);

SourceVideo _source({
  MediaDimensions size = _hd,
  SourceCodec codec = SourceCodec.h264,
  int? bitrate = 5000000,
  bool hasAudio = true,
}) => SourceVideo(
  dimensions: size,
  duration: _length,
  codec: codec,
  videoBitrate: bitrate,
  hasAudio: hasAudio,
);

EditRecipe _recipe({
  GeometryPart? geometry,
  VideoPart? video,
  MediaDimensions size = _hd,
}) => EditRecipe(source: RecipeSource(size), geometry: geometry, video: video);

VideoPart _trim(int start, int end, {bool muted = false}) => VideoPart(
  trim: VideoTrim(Duration(seconds: start), Duration(seconds: end)),
  muted: muted,
);

void main() {
  group('the steps whose bitrate follows the short side', () {
    test('by the frame they make, never above the source', () {
      int rate(CompressionPreset step, MediaDimensions size, {int? own}) =>
          CompressionPlan.of(
            _source(size: size, bitrate: own ?? 50000000),
            step: step,
          ).videoBitrate;

      expect(
        [for (final step in CompressionPreset.bySide) rate(step, _hd)],
        [750000, 1000000, 2600000, 6800000],
      );
      const square = MediaDimensions(2000, 2000);
      expect(rate(CompressionPreset.side1280, square), 6800000);
      expect(rate(CompressionPreset.side854, square), 2600000);
      expect(rate(CompressionPreset.side1280, _hd, own: 900000), 900000);
    });

    test('the steps before them keep one bitrate for every frame', () {
      for (final step in [
        CompressionPreset.tiny,
        ...CompressionPreset.shared,
      ]) {
        expect(
          step.videoBitrateFor(const MediaDimensions(1080, 1080)),
          step.videoBitrate,
        );
      }
    });
  });

  group('the estimated size', () {
    int? bytes({
      SourceVideo? source,
      CompressionPreset? step = CompressionPreset.high,
      EditRecipe? recipe,
      bool overlaid = false,
      int? sourceBytes,
    }) => VideoOutput.of(
      source ?? _source(),
      step: step,
      recipe: recipe,
      overlaid: overlaid,
      sourceBytes: sourceBytes,
    ).estimatedBytes;

    test('of encoded samples is their bitrates over the time that plays', () {
      // 3000 + 64 kbit for 10 s; for 4 s; without the sound.
      expect(bytes(), 3830000);
      expect(bytes(recipe: _recipe(video: _trim(2, 6))), 1532000);
      expect(bytes(recipe: _recipe(video: _trim(2, 6, muted: true))), 1500000);
      expect(bytes(source: _source(hasAudio: false)), 3750000);
      expect(
        bytes(sourceBytes: 1),
        3830000,
        reason: 'the size of the source says nothing about an encoded video',
      );
    });

    const top = CompressionPreset.veryHigh;

    test('of copied samples is the share of the file', () {
      expect(bytes(step: top, sourceBytes: 7000000), 7000000);
      expect(
        bytes(
          step: top,
          sourceBytes: 7000000,
          recipe: _recipe(video: _trim(0, 5)),
        ),
        3500000,
      );
    });

    test('of copied samples without their sound is the picture\'s share', () {
      const muted = VideoPart(muted: true);
      expect(
        bytes(
          step: top,
          sourceBytes: 7000000,
          recipe: _recipe(video: muted),
        ),
        6250000,
      );
    });

    test('of a copy of unknown weight is worked out from its bitrate', () {
      expect(bytes(step: top), (5000000 + 64000) * 10 ~/ 8);
      expect(bytes(step: null, source: _source(bitrate: null)), isNull);
    });

    test('a trimmed start is encoded, a trimmed end copied', () {
      VideoOutput of(VideoPart video) => VideoOutput.of(
        _source(),
        step: top,
        recipe: _recipe(video: video),
        sourceBytes: 20000000,
      );

      expect(of(_trim(0, 5)).compression.passthrough, isTrue);
      expect(of(_trim(0, 5)).estimatedBytes, 10000000);
      expect(of(_trim(5, 10)).compression.passthrough, isFalse);
      expect(of(_trim(5, 10)).estimatedBytes, (5000000 + 64000) * 5 ~/ 8);
    });

    test('a crop and an overlay are encoded', () {
      final half = GeometryPart.full(
        _hd,
      ).copyWith(size: SourceSize(960, 1080));
      final cropped = VideoOutput.of(
        _source(),
        step: top,
        recipe: _recipe(geometry: half),
      );
      expect(cropped.compression.size, const MediaDimensions(960, 1080));
      expect(cropped.compression.passthrough, isFalse);
      expect(
        VideoOutput.of(
          _source(),
          step: top,
          overlaid: true,
        ).compression.passthrough,
        isFalse,
      );
    });
  });

  test('a geometry made on a proxy is measured on the source', () {
    const proxy = MediaDimensions(960, 540);
    final output = VideoOutput.of(
      _source(),
      recipe: _recipe(
        size: proxy,
        geometry: GeometryPart.full(
          proxy,
        ).copyWith(size: SourceSize(480, 540), quarterTurns: 1),
      ),
    );
    expect(output.compression.size, const MediaDimensions(1080, 960));
    expect(output.geometry!.size, SourceSize(960, 1080));
  });
}
