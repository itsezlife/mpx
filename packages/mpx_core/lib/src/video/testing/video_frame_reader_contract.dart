import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pipeline/cancellation_token.dart';
import 'package:mpx_core/src/video/video_frame_reader.dart';

/// What a [VideoFrameReader] contract run needs.
final class VideoFrameReaderHarness {
  /// Creates a harness around [reader].
  const VideoFrameReaderHarness({
    required this.reader,
    required this.size,
    required this.duration,
    required this.frameDuration,
    required this.release,
    this.unreadable,
    this.firstFrame = Duration.zero,
  });

  /// The implementation under test, over a video that reads.
  final VideoFrameReader reader;

  /// The upright size of that video.
  final MediaDimensions size;

  /// How long it is: two seconds or more.
  final Duration duration;

  /// The longest one of its frames shows.
  final Duration frameDuration;

  /// Releases [reader].
  final FutureOr<void> Function() release;

  /// A reader over something that is no video, or null when none can be
  /// made.
  final VideoFrameReader? unreadable;

  /// When the video's first frame shows: later than zero where its sound
  /// begins before its picture. Half a second at most.
  final Duration firstFrame;
}

/// The contract every [VideoFrameReader] meets: the frame of a time, at the
/// size asked for, answers in order, and nothing after a cancel or a release.
abstract final class VideoFrameReaderContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<VideoFrameReaderHarness> Function() create) {
    group('VideoFrameReader contract', () {
      late VideoFrameReaderHarness harness;
      late VideoFrameReader reader;

      setUp(() async {
        harness = await create();
        reader = harness.reader;
      });
      tearDown(() => harness.release());

      Future<VideoFrame> frameAt(Duration position, {int? maxSide}) async {
        final frame = await reader.frameAt(position, maxSide: maxSide);
        addTearDown(frame!.dispose);
        return frame;
      }

      test('gives the frame that shows at a time, whole', () async {
        const position = Duration(milliseconds: 1010);
        final frame = await frameAt(position);

        expect(frame.time, lessThanOrEqualTo(position));
        expect(position - frame.time, lessThan(harness.frameDuration));
        expect(frame.image.width, harness.size.width);
        expect(frame.image.height, harness.size.height);
        expect((await frameAt(position)).time, frame.time);
      });

      test('clamps the time to the video', () async {
        expect(
          (await frameAt(const Duration(seconds: -1))).time,
          harness.firstFrame,
        );
        // Where there is no picture yet, the first one stands for it.
        expect((await frameAt(Duration.zero)).time, harness.firstFrame);

        final last = await frameAt(harness.duration * 2);
        expect(last.time, lessThanOrEqualTo(harness.duration));
        expect(
          harness.duration - last.time,
          lessThanOrEqualTo(harness.frameDuration * 2),
        );
      });

      test('fits the longer side, in shape, and never scales up', () async {
        final longSide = math.max(harness.size.width, harness.size.height);
        final small = await frameAt(Duration.zero, maxSide: longSide ~/ 4);
        final image = small.image;
        expect(
          math.max(image.width, image.height),
          lessThanOrEqualTo(longSide ~/ 4),
        );
        expect(
          image.width / image.height,
          closeTo(harness.size.width / harness.size.height, 0.05),
        );

        final large = await frameAt(Duration.zero, maxSide: longSide * 2);
        expect(large.image.width, harness.size.width);
      });

      test('a nearby frame is inside the video', () async {
        final frame = await reader.frameAt(
          const Duration(milliseconds: 1500),
          maxSide: 64,
          precision: VideoFramePrecision.nearby,
        );
        addTearDown(frame!.dispose);

        expect(frame.time, greaterThanOrEqualTo(Duration.zero));
        expect(frame.time, lessThanOrEqualTo(harness.duration));
      });

      test('answers requests made at once in their order', () async {
        final answered = <int>[];
        await Future.wait([
          for (final (index, milliseconds) in [1500, 0, 700].indexed)
            frameAt(
              Duration(milliseconds: milliseconds),
              maxSide: 64,
            ).then((_) => answered.add(index)),
        ]);

        expect(answered, [0, 1, 2]);
      });

      test('a cancelled request ends without a frame, the next one has its '
          'own', () async {
        final cancellation = CancellationToken();
        final cancelled = reader.frameAt(
          const Duration(seconds: 1),
          cancellation: cancellation,
        );
        final next = frameAt(Duration.zero);
        cancellation.cancel();

        expect(await cancelled, isNull);
        expect((await next).time, harness.firstFrame);
      });

      test('a video that cannot be read fails', () async {
        final unreadable = harness.unreadable;
        if (unreadable == null) return markTestSkipped('nothing unreadable');

        await expectLater(
          unreadable.frameAt(Duration.zero),
          throwsA(
            isA<VideoFrameFailed>().having(
              (error) => error.code,
              'code',
              isNotEmpty,
            ),
          ),
        );
      });

      test('a released reader ends every request without a frame', () async {
        final waiting = reader.frameAt(const Duration(seconds: 1));
        await harness.release();

        expect(await waiting, isNull);
        expect(await reader.frameAt(Duration.zero), isNull);
      });
    });
  }
}
