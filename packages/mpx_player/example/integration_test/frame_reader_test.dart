import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player_example/local_media.dart';

import 'grey_frame.dart';

/// The VideoFrameReader contract on the platform's own decoders, and which
/// frame it gives, read off the picture itself.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late LocalMedia media;

  setUpAll(() async => media = await LocalMedia.start());
  tearDownAll(() => media.close());

  void contract(
    String name,
    MediaKey key, {
    required MediaDimensions size,
    required Duration duration,
    required Duration frameDuration,
  }) => group(name, () {
    VideoFrameReaderContract.run(() {
      final reader = media.backend.openFrames(key);
      final unreadable = media.backend.openFrames(LocalMedia.garbage);
      addTearDown(unreadable.release);
      return VideoFrameReaderHarness(
        reader: reader,
        size: size,
        duration: duration,
        frameDuration: frameDuration,
        release: reader.release,
        unreadable: unreadable,
      );
    });
  });

  contract(
    'through the bytes cache',
    LocalMedia.clip,
    size: const MediaDimensions(256, 144),
    duration: const Duration(seconds: 12),
    frameDuration: const Duration(milliseconds: 42),
  );
  for (final (name, key) in [
    ('turned by its track', LocalMedia.turned),
    ('a file on the device', LocalMedia.file),
  ]) {
    contract(
      name,
      key,
      size: const MediaDimensions(108, 192),
      duration: const Duration(seconds: 6),
      frameDuration: const Duration(milliseconds: 40),
    );
  }

  // The first frame stands for the time before it, and is told as of then.
  contract(
    'begins at 500 ms',
    LocalMedia.late,
    size: const MediaDimensions(320, 180),
    duration: const Duration(milliseconds: 2500),
    frameDuration: const Duration(milliseconds: 34),
  );

  group('the picture', () {
    late VideoFrameReader reader;

    setUp(() {
      final opened = media.backend.openFrames(LocalMedia.turned);
      addTearDown(opened.release);
      reader = opened;
    });

    Future<(Duration, GreyFrame)> read(int milliseconds) async {
      final frame = await reader.frameAt(Duration(milliseconds: milliseconds));
      final grey = await GreyFrame.of(frame!.image);
      frame.dispose();
      return (frame.time, grey);
    }

    test('is the frame that shows at the time, not a neighbour', () async {
      for (final (asked, index) in [
        (0, 0),
        (39, 0),
        (40, 1),
        (1010, 25),
        (3999, 99),
        (4000, 100),
        (4279, 106),
        (5999, 149),
        (9000, 149),
      ]) {
        final (time, grey) = await read(asked);
        expect(grey.index, index, reason: 'asked for $asked ms');
        expect(time, GreyFrame.duration * index, reason: 'asked for $asked ms');
      }
    });

    test('asked for again at its own time is the same', () async {
      final frames = media.backend.openFrames(LocalMedia.clip);
      addTearDown(frames.release);
      // 24 frames a second: no frame starts on a whole microsecond.
      final first = await frames.frameAt(const Duration(milliseconds: 1100));
      final again = await frames.frameAt(first!.time);
      expect(again!.time, first.time);
      first.dispose();
      again.dispose();
    });

    test('is the first one before a video begins', () async {
      for (final key in [LocalMedia.late, LocalMedia.lateUnlisted]) {
        final frames = media.backend.openFrames(key);
        addTearDown(frames.release);
        for (final asked in const [
          Duration.zero,
          Duration(milliseconds: 30),
        ]) {
          final frame = (await frames.frameAt(asked))!;
          final grey = await GreyFrame.of(frame.image);
          expect(frame.time, asked, reason: '$key');
          expect(grey.topLeft, inInclusiveRange(50, 80), reason: '$key');
          frame.dispose();
        }
      }
    });

    test('is upright, the block in the top left corner', () async {
      final (_, grey) = await read(2000);
      expect(grey.topLeft, greaterThan(240));
      expect(grey.topRight, lessThan(120));
      expect(grey.bottomLeft, lessThan(120));
      expect(grey.bottomRight, lessThan(120));
    });

    test('a nearby one is within a second or so', () async {
      final frame = await reader.frameAt(
        const Duration(milliseconds: 2500),
        maxSide: 64,
        precision: VideoFramePrecision.nearby,
      );
      expect(
        (frame!.time - const Duration(milliseconds: 2500)).abs(),
        lessThanOrEqualTo(const Duration(milliseconds: 1040)),
      );
      expect(frame.image, isA<ui.Image>());
      frame.dispose();
    });
  });
}
