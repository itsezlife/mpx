import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _key = MediaKey.remote('gif-1');
const _spec = AssetSpec(pixelWidth: 64, pixelHeight: 64);
const _profile = AssetProfile();
const _rect = Rect.fromLTWH(0, 0, 40, 40);

void main() {
  late FakeAssetProducer producer;
  late AssetCacheScope scope;
  late Canvas canvas;

  setUp(() {
    producer = FakeAssetProducer();
    scope = AssetCacheScope(
      producer: producer,
      clock: PlaybackClock(ticks: ManualPlaybackTickSource()),
    );
    canvas = Canvas(PictureRecorder());
  });
  tearDown(() => scope.dispose());

  group('the stand-in chain', () {
    test('a thumbnail keeps the preview under it, content the thumbnail', () {
      final binding = scope.attach(_key, _spec, _profile);
      final preview = producer.last.advance(AssetStage.preview);

      final thumbnail = producer.last.advance(AssetStage.placeholder);

      expect(preview.isDisposed, isFalse);
      expect(binding.paintStandIn(canvas, _rect), isTrue);
      expect(preview.paints, hasLength(1));

      producer.last.advance(AssetStage.firstFrame);

      expect(preview.isDisposed, isTrue);
      expect(thumbnail.isDisposed, isFalse);
      expect(binding.paintStandIn(canvas, _rect), isTrue);
      expect(thumbnail.paints, hasLength(1));
    });

    test('content with no thumbnail rises over the preview', () {
      final binding = scope.attach(_key, _spec, _profile);
      final preview = producer.last.advance(AssetStage.preview);

      producer.last.advance(AssetStage.full);

      expect(binding.paintStandIn(canvas, _rect), isTrue);
      expect(preview.paints, hasLength(1));
    });

    test('the thumbnail painted opaque lets the preview go', () {
      final binding = scope.attach(_key, _spec, _profile);
      final preview = producer.last.advance(AssetStage.preview);
      producer.last.advance(AssetStage.placeholder);

      binding.paint(canvas, _rect, opacity: 0.5);
      expect(preview.isDisposed, isFalse);
      binding.paint(canvas, _rect);

      expect(preview.isDisposed, isTrue);
      expect(binding.paintStandIn(canvas, _rect), isFalse);
    });

    test('detaching lets the preview go', () {
      final binding = scope.attach(_key, _spec, _profile);
      final preview = producer.last.advance(AssetStage.preview);
      producer.last.advance(AssetStage.placeholder);

      binding.detach();

      expect(preview.isDisposed, isTrue);
    });
  });

  group('stand-in kept under arriving content', () {
    test(
      'the thumbnail outlives the stage that replaces it until released',
      () {
        final binding = scope.attach(_key, _spec, _profile);
        final thumbnail = producer.last.advance(AssetStage.placeholder);
        expect(binding.paintStandIn(canvas, _rect), isFalse);

        producer.last.advance(AssetStage.firstFrame);

        expect(thumbnail.isDisposed, isFalse);
        expect(binding.paintStandIn(canvas, _rect), isTrue);
        expect(thumbnail.paints, hasLength(1));
        expect(thumbnail.paints.single.rect, _rect);

        binding.releaseStandIn();

        expect(thumbnail.isDisposed, isTrue);
        expect(binding.paintStandIn(canvas, _rect), isFalse);
      },
    );

    test('the thumbnail is placed as the profile fits, like the content', () {
      final binding = scope.attach(
        _key,
        _spec,
        const AssetProfile(fit: AssetFit.cover),
      );
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);

      binding.paintStandIn(canvas, _rect);

      expect(thumbnail.paints.single.context.fit, AssetFit.cover);
    });

    test('content that arrives with no thumbnail has no stand-in', () {
      final binding = scope.attach(_key, _spec, _profile);

      producer.last.advance(AssetStage.firstFrame);

      expect(binding.paintStandIn(canvas, _rect), isFalse);
    });

    test('a later stage keeps it: the fade can outlast the first frame', () {
      final binding = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);
      producer.last.advance(AssetStage.full);

      expect(thumbnail.isDisposed, isFalse);
      expect(binding.paintStandIn(canvas, _rect), isTrue);
    });

    test('a binding attached after the content arrived has none', () {
      final first = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);

      final late = scope.attach(_key, _spec, _profile);

      expect(late.paintStandIn(canvas, _rect), isFalse);
      expect(first.paintStandIn(canvas, _rect), isTrue);
      expect(thumbnail.isDisposed, isFalse);
    });

    test('it is freed only when every binding that waited released it', () {
      final one = scope.attach(_key, _spec, _profile);
      final two = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);

      one.releaseStandIn();
      expect(thumbnail.isDisposed, isFalse);
      expect(two.paintStandIn(canvas, _rect), isTrue);

      two.releaseStandIn();
      expect(thumbnail.isDisposed, isTrue);
    });

    test('painting the content opaque releases it, translucent does not', () {
      final binding = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);

      binding.paint(canvas, _rect, opacity: 0.5);
      expect(thumbnail.isDisposed, isFalse);

      binding.paint(canvas, _rect);
      expect(thumbnail.isDisposed, isTrue);
    });

    test('painting the thumbnail itself does not release it', () {
      final binding = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);

      binding.paint(canvas, _rect);

      expect(thumbnail.isDisposed, isFalse);
      expect(thumbnail.paints, hasLength(1));
    });

    test('releasing twice changes nothing', () {
      final one = scope.attach(_key, _spec, _profile);
      final two = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);

      one
        ..releaseStandIn()
        ..releaseStandIn();

      expect(thumbnail.isDisposed, isFalse);
      expect(two.paintStandIn(canvas, _rect), isTrue);
    });

    test('detaching gives the hold back like a release', () {
      final binding = scope.attach(_key, _spec, _profile);
      final thumbnail = producer.last.advance(AssetStage.placeholder);
      producer.last.advance(AssetStage.firstFrame);

      binding.detach();

      expect(thumbnail.isDisposed, isTrue);
    });
  });

  group('a profile without raster previews', () {
    const noRaster = AssetProfile(rasterPreview: false);

    test('shows nothing at a raster preview, then the content at once', () {
      final binding = scope.attach(_key, _spec, noRaster);
      final preview = producer.last.advance(AssetStage.preview);

      expect(binding.readiness.stage, AssetStage.none);
      binding.paint(canvas, _rect);
      expect(preview.paints, isEmpty);

      final content = producer.last.advance(AssetStage.full);

      expect(binding.readiness.stage, AssetStage.full);
      expect(binding.paintStandIn(canvas, _rect), isFalse);
      expect(preview.isDisposed, isTrue);
      binding.paint(canvas, _rect);
      expect(content.paints, hasLength(1));
    });

    test('a thumbnail rises over the placeholder, not the preview', () {
      final binding = scope.attach(_key, _spec, noRaster);
      producer.last.advance(AssetStage.preview);
      final thumbnail = producer.last.advance(AssetStage.placeholder);

      expect(binding.readiness.stage, AssetStage.placeholder);
      expect(binding.paintStandIn(canvas, _rect), isFalse);

      producer.last.advance(AssetStage.firstFrame);

      expect(binding.paintStandIn(canvas, _rect), isTrue);
      expect(thumbnail.paints, hasLength(1));
    });

    test('an outline preview is shown and kept as before', () {
      final binding = scope.attach(_key, _spec, noRaster);
      producer.last.describe(
        const MediaDescriptor(
          key: _key,
          preview: MediaPreview.outline('M0 0L1 1z', MediaDimensions(1, 1)),
        ),
      );
      final outline = producer.last.advance(AssetStage.preview);

      expect(binding.readiness.stage, AssetStage.preview);

      producer.last.advance(AssetStage.full);

      expect(binding.paintStandIn(canvas, _rect), isTrue);
      expect(outline.paints, hasLength(1));
    });

    test('a surface that shows it keeps it beside one that does not', () {
      final shows = scope.attach(_key, _spec, _profile);
      final hides = scope.attach(_key, _spec, noRaster);
      final preview = producer.last.advance(AssetStage.preview);

      expect(shows.readiness.stage, AssetStage.preview);
      expect(hides.readiness.stage, AssetStage.none);

      producer.last.advance(AssetStage.full);

      expect(hides.paintStandIn(canvas, _rect), isFalse);
      expect(shows.paintStandIn(canvas, _rect), isTrue);
      expect(preview.isDisposed, isFalse);
      shows.releaseStandIn();
      expect(preview.isDisposed, isTrue);
    });
  });
}
