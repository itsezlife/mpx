import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/video/video_surface.dart';

/// What a [VideoSurface] contract run needs.
final class VideoSurfaceHarness {
  /// Creates a harness around [surface].
  const VideoSurfaceHarness({
    required this.surface,
    required this.size,
    required this.settle,
    required this.release,
    this.unplayable,
    this.tolerance = Duration.zero,
    this.attempts = 200,
  });

  /// The implementation under test, just made and best still loading, over a
  /// video that plays and is at least [minimumDuration] long.
  final VideoSurface surface;

  /// The upright size of that video.
  final MediaDimensions size;

  /// Lets the surface's work run, and a playing video move on a little: less
  /// than [longestSettle].
  final Future<void> Function() settle;

  /// Releases [surface].
  final FutureOr<void> Function() release;

  /// A surface over something that does not play, or null when none can be
  /// made.
  final VideoSurface? unplayable;

  /// How far a reported position may be off: a frame or two for a real
  /// player.
  final Duration tolerance;

  /// How many [settle]s a test waits for something before it fails.
  final int attempts;

  /// The shortest video the suite works with.
  static const Duration minimumDuration = Duration(seconds: 5);

  /// The longest a [settle] may move a playing video.
  static const Duration longestSettle = Duration(milliseconds: 400);
}

/// The contract every [VideoSurface] meets: it opens by itself, keeps what is
/// asked meanwhile, loops inside its range and is silent once released.
abstract final class VideoSurfaceContract {
  static final VideoTrim _secondToThird = VideoTrim(
    const Duration(seconds: 1),
    const Duration(seconds: 2),
  );

  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<VideoSurfaceHarness> Function() create) {
    group('VideoSurface contract', () {
      late VideoSurfaceHarness harness;
      late VideoSurface surface;

      setUp(() async {
        harness = await create();
        surface = harness.surface;
      });
      tearDown(() => harness.release());

      Future<void> until(bool Function() done, [String what = '']) async {
        for (var i = 0; i < harness.attempts; i++) {
          if (done()) return;
          await harness.settle();
        }
        fail(
          'Never happened: $what; '
          'last ${surface.state.value} at ${surface.position}',
        );
      }

      Future<VideoSurfaceState$Ready> ready() async {
        await until(
          () => surface.state.value is VideoSurfaceState$Ready,
          'ready',
        );
        return surface.state.value as VideoSurfaceState$Ready;
      }

      bool isAt(Duration position) =>
          (surface.position - position).abs() <= harness.tolerance;

      // From [position], not later than a settle after it.
      bool isJustAfter(Duration position) =>
          surface.position >= position - harness.tolerance &&
          surface.position <=
              position + VideoSurfaceHarness.longestSettle + harness.tolerance;

      test('opens by itself, still and at the start', () async {
        expect(surface.state.value.playing, isFalse);

        final state = await ready();

        expect(state.size, harness.size);
        expect(
          state.duration,
          greaterThanOrEqualTo(VideoSurfaceHarness.minimumDuration),
        );
        expect(state.playing, isFalse);
        expect(surface.position, Duration.zero);
      });

      test('plays and pauses', () async {
        await ready();

        surface.play();
        await until(() => surface.state.value.playing, 'playing');
        await until(
          () => surface.position > harness.tolerance,
          'a moving playhead',
        );

        surface.pause();
        await until(() => !surface.state.value.playing, 'paused');
        final stopped = surface.position;
        await harness.settle();
        await harness.settle();
        expect(isAt(stopped), isTrue);
      });

      test('keeps what is asked while it opens', () async {
        surface
          ..setLoop(_secondToThird)
          ..seekTo(const Duration(milliseconds: 1200))
          ..play();
        expect(surface.state.value.playing, isTrue);

        await ready();
        await until(() => surface.state.value.playing, 'playing');
        await until(
          () => isJustAfter(const Duration(milliseconds: 1200)),
          'the kept seek',
        );
      });

      test('seeks, clamped to the video', () async {
        final state = await ready();

        surface.seekTo(const Duration(seconds: 3));
        await until(() => isAt(const Duration(seconds: 3)), 'the seek');
        surface.seekTo(const Duration(days: 1));
        await until(() => isAt(state.duration), 'the end');
        surface.seekTo(const Duration(seconds: -1));
        await until(() => isAt(Duration.zero), 'the start');
      });

      test('of quick seeks the last counts, and none comes after it', () async {
        await ready();
        for (var tenth = 1; tenth <= 30; tenth++) {
          surface.seekTo(Duration(milliseconds: tenth * 100));
        }
        await until(() => isAt(const Duration(seconds: 3)), 'the last seek');
        for (var i = 0; i < 5; i++) {
          await harness.settle();
          expect(isAt(const Duration(seconds: 3)), isTrue);
        }

        surface
          ..seekTo(const Duration(seconds: 1))
          ..seekTo(const Duration(seconds: 2))
          ..play();
        await until(
          () => isJustAfter(const Duration(seconds: 2)),
          'a start from the last seek',
        );
      });

      test('loops inside its range', () async {
        await ready();
        surface
          ..setLoop(_secondToThird)
          ..play();
        await until(() => isJustAfter(_secondToThird.start), 'the loop');

        var wraps = 0;
        var last = surface.position;
        await until(() {
          final now = surface.position;
          expect(
            now,
            greaterThanOrEqualTo(_secondToThird.start - harness.tolerance),
          );
          expect(
            now,
            lessThanOrEqualTo(_secondToThird.end + harness.tolerance),
          );
          if (now + harness.tolerance < last) wraps++;
          last = now;
          return wraps == 2;
        }, 'two turns of the loop');
        expect(surface.state.value.playing, isTrue);
      });

      test('a playhead left outside a new range stays while paused and jumps '
          'when it plays', () async {
        await ready();
        surface.seekTo(const Duration(seconds: 4));
        await until(() => isAt(const Duration(seconds: 4)), 'the seek');

        surface.setLoop(_secondToThird);
        await harness.settle();
        expect(isAt(const Duration(seconds: 4)), isTrue);

        surface.play();
        await until(() => isJustAfter(_secondToThird.start), 'the loop');

        surface.setLoop(
          VideoTrim(const Duration(seconds: 3), const Duration(seconds: 4)),
        );
        await until(
          () => isJustAfter(const Duration(seconds: 3)),
          'the new loop',
        );

        surface.setLoop(null);
        await until(
          () => surface.position > const Duration(seconds: 4),
          'the whole video',
        );
      });

      test('takes a sound switch at any time', () async {
        surface.setMuted(muted: true);
        await ready();
        surface
          ..setMuted(muted: false)
          ..setMuted(muted: true);
      });

      test('gives frames of its video without moving it', () async {
        await ready();
        final frame = await surface.frames.frameAt(
          const Duration(seconds: 2),
          maxSide: 64,
        );
        addTearDown(frame!.dispose);

        expect(frame.time, lessThanOrEqualTo(const Duration(seconds: 2)));
        expect(surface.position, Duration.zero);
      });

      test('one with effects tells which frame its picture stands on, until '
          'it has another', () async {
        if (surface.effects == null) return markTestSkipped('has no effects');
        await ready();
        final standing = surface.standingAt;
        // A frame no longer than a tenth of a second.
        bool isOn(Duration position) => switch (standing.value) {
          final at? =>
            at <= position + harness.tolerance &&
                at > position - const Duration(milliseconds: 100),
          null => false,
        };
        await until(() => isOn(Duration.zero), 'the first frame');

        surface.seekTo(const Duration(seconds: 3));
        await until(() => isOn(const Duration(seconds: 3)), 'the frame sought');

        surface.play();
        await until(() => standing.value == null, 'moving frames');
        surface.pause();
        await until(() => standing.value != null, 'the frame it stopped at');
        final stopped = standing.value!;
        expect(stopped, greaterThanOrEqualTo(const Duration(seconds: 3)));
        final frame = await surface.frames.frameAt(stopped, maxSide: 16);
        addTearDown(frame!.dispose);
        expect(
          (frame.time - stopped).abs(),
          lessThanOrEqualTo(const Duration(milliseconds: 1)),
          reason: 'the time is the start of its frame',
        );

        // A seek to where it is changes no frame.
        surface.seekTo(stopped);
        await harness.settle();
        await harness.settle();
        expect(standing.value, stopped);
      });

      test('fails, not playing, on what does not play', () async {
        final unplayable = harness.unplayable;
        if (unplayable == null) return markTestSkipped('nothing unplayable');
        unplayable.play();

        await until(
          () => unplayable.state.value is VideoSurfaceState$Failed,
          'failed',
        );
        final state = unplayable.state.value as VideoSurfaceState$Failed;
        expect(state.code, isNotEmpty);
        expect(state.playing, isFalse);
      });

      test('does nothing once released', () async {
        await ready();
        await harness.release();
        var heard = 0;
        surface.state.addListener(() => heard++);

        surface
          ..play()
          ..seekTo(const Duration(seconds: 1))
          ..setLoop(_secondToThird)
          ..setMuted(muted: true)
          ..pause();
        await harness.settle();

        expect(heard, 0);
      });
    });
  }
}
