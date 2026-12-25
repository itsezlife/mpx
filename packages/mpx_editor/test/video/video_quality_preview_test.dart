import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'video_driver.dart';

/// A video with its quality steps open and a preview over it, whose files and
/// players are the test's.
final class _Driver {
  _Driver({
    VideoEditPolicy policy = _playingOn,
    Duration duration = const Duration(seconds: 60),
    VideoPart? part,
    this.isSlow = false,
    bool isQuiet = true,
    FakeVideoEffectChain? effects,
  }) : video = VideoDriver(
         policy: policy,
         duration: duration,
         part: part,
         effects: effects,
       ) {
    preview = VideoQualityPreview(
      video: video.tools,
      path: '/clip.mp4',
      excerpts: excerpts,
      open: _open,
      startTimer: video.timers.start,
    )..addListener(() => phases.add(preview.value));
    video.tools.openQuality();
    // What the opened steps ask for has tests of its own.
    if (isQuiet) preview.stop();
    phases.clear();
  }

  final VideoDriver video;

  /// Whether an excerpt shows a frame only when the test lands it.
  final bool isSlow;
  final FakeVideoExcerpts excerpts = FakeVideoExcerpts();
  final List<FakeVideoSurface> players = [];
  final Set<FakeVideoSurface> open = {};
  final List<QualityPreviewPhase> phases = [];
  late final VideoQualityPreview preview;

  /// How long an excerpt's player takes to move once it is told to.
  Duration startup = Duration.zero;

  /// How long each next start takes, in turn, in place of [startup].
  List<Duration> startups = const [];
  int _starts = 0;
  final Map<FakeVideoSurface, Duration> _delays = {};

  QualityPreviewPlayer _open(String path) {
    final surface = FakeVideoSurface(
      duration: excerpts.last.range.duration,
      autoReady: false,
    )..holdsPicture = isSlow;
    surface.open();
    players.add(surface);
    open.add(surface);
    return QualityPreviewPlayer(
      surface: surface,
      release: () async {
        open.remove(surface);
        surface.release();
      },
    );
  }

  FakeVideoSurface get original => video.surface;
  FakeVideoSurface get excerpt => players.last;
  VideoTrim get range => excerpts.last.range;

  /// Chooses the offered step at [index]; the two lowest are encoded.
  void choose([int index = 0]) =>
      video.tools.selectStep(video.value.quality.steps[index]);

  void begin([CompressionPreset? step]) => preview.begin(
    PreparationEdits(
      recipe: EditRecipe(
        source: const RecipeSource(
          MediaDimensions(1920, 1080),
          duration: Duration(seconds: 60),
        ),
      ),
      settings: ExportSettings(videoStep: step ?? video.value.quality.step),
      directory: '/edits',
    ),
  );

  /// Makes what is asked for: a frame to be seen first, and the excerpt.
  Future<void> make() async {
    while (excerpts.last.isRunning) {
      excerpts.last.complete();
      await pumpEventQueue();
    }
  }

  /// Makes only the frame that is seen first.
  Future<void> makeStill() async {
    excerpts.last.complete();
    await pumpEventQueue();
    pass(_ms * 100);
  }

  /// Whether the frame is seen in place of the original.
  bool get isStillShown => preview.value.still?.isShown ?? false;

  /// How much longer the original stands still though it plays.
  Duration stall = Duration.zero;

  /// Lets time pass for the two players and the timers.
  void pass(Duration time) {
    const step = Duration(milliseconds: 5);
    for (var left = time; left > Duration.zero; left -= step) {
      stall > Duration.zero ? stall -= step : original.advance(step);
      for (final player in open.toList()) {
        if (!player.state.value.playing) {
          _delays.remove(player);
        } else if (!_delays.containsKey(player)) {
          _delays[player] = startups.isEmpty
              ? startup
              : startups[_starts++ % startups.length];
        }
        if (!player.state.value.playing) continue;
        if (_delays[player] case final left? when left > Duration.zero) {
          _delays[player] = left - step;
        } else {
          player.advance(step);
        }
      }
      video.timers.elapse(step);
    }
  }

  /// Everything the preview holds is given back.
  Future<void> expectNothingHeld() async {
    await pumpEventQueue();
    expect(excerpts.held, isEmpty, reason: 'files and encoder');
    expect(open, isEmpty, reason: 'players');
    expect(video.timers.pending, 0, reason: 'timers');
  }

  bool get isShowing => preview.value is QualityPreviewPhase$Showing;

  /// How far the picture shown is from the original's.
  Duration get gap => range.start + excerpt.position - original.position;
}

/// Android's steps over a video that plays on under them, as a host may have
/// it.
const VideoEditPolicy _playingOn = VideoEditPolicy(
  playback: VideoPlayback.$Desktop,
  previewsStill: false,
);

const _ms = Duration(milliseconds: 1);
const _s = Duration(seconds: 1);

/// Rows: where the preview is.
enum _From { idle, chosen, making, aiming, showing }

/// What the phase is after the event, by its name.
String _nameOf(QualityPreviewPhase phase) => switch (phase) {
  QualityPreviewPhase$Idle() => 'idle',
  QualityPreviewPhase$Chosen() => 'chosen',
  QualityPreviewPhase$Making() => 'making',
  QualityPreviewPhase$Aiming() => 'aiming',
  QualityPreviewPhase$Showing() => 'showing',
};

Future<_Driver> _at(_From from) async {
  final d = _Driver(isSlow: true);
  if (from == _From.idle) return d;
  d.choose();
  if (from == _From.chosen) return d;
  d.begin();
  if (from == _From.making) return d;
  await d.make();
  if (from == _From.aiming) return d;
  d.pass(_ms * 60);
  d.excerpt.land();
  d.pass(_ms * 200);
  return d;
}

void main() {
  group('phase and event', () {
    // The columns are _From, in order. A dash: nothing happens.
    final table = <(String, Future<void> Function(_Driver), List<String>)>[
      (
        'another step',
        (d) async => d.choose(1),
        ['chosen', 'chosen', 'chosen', 'chosen', 'chosen'],
      ),
      (
        'the step it has',
        (d) async => d.video.tools.selectStep(d.video.value.quality.step),
        ['-', '-', '-', '-', '-'],
      ),
      ('begin', (d) async => d.begin(), ['-', 'making', '-', '-', '-']),
      (
        'begin with the files of an earlier step',
        (d) async => d.begin(CompressionPreset.veryLow),
        ['-', '-', '-', '-', '-'],
      ),
      (
        'the excerpt is made',
        (d) async => d.excerpts.made.isEmpty ? null : await d.make(),
        ['-', '-', 'aiming', '-', '-'],
      ),
      (
        'it cannot be made, or gives way to an export',
        (d) async {
          if (d.excerpts.made.isNotEmpty) d.excerpts.last.fail();
          await pumpEventQueue();
        },
        ['-', '-', 'idle', '-', '-'],
      ),
      (
        'its picture is there',
        (d) async {
          if (d.players.isEmpty) return;
          d.pass(_ms * 60);
          d.excerpt.land();
          d.pass(_ms * 200);
        },
        ['-', '-', '-', 'showing', '-'],
      ),
      (
        'it cannot be played',
        (d) async {
          if (d.players.isNotEmpty) d.excerpt.fail();
          d.pass(_ms * 60);
        },
        ['-', '-', '-', 'idle', 'idle'],
      ),
      (
        'the original fails',
        (d) async {
          d.original.fail();
          d.pass(_ms * 60);
        },
        ['-', '-', '-', 'idle', 'idle'],
      ),
      (
        'the original is moved out of the range',
        (d) async {
          d.original.seekTo(_s * 40);
          d.pass(_ms * 60);
        },
        ['-', '-', '-', 'idle', 'idle'],
      ),
      (
        'the original is moved inside of it',
        (d) async {
          d.original.seekTo(_s * 2);
          d.pass(_ms * 60);
        },
        ['-', '-', '-', '-', 'aiming'],
      ),
      (
        'the steps are closed',
        (d) async => d.video.tools.closeQuality(),
        ['-', 'idle', 'idle', 'idle', 'idle'],
      ),
      (
        'a step back in the history',
        (d) async => d.video.tools.restore(null),
        ['-', 'idle', 'idle', 'idle', 'idle'],
      ),
      (
        'stop',
        (d) async => d.preview.stop(),
        ['-', 'idle', 'idle', 'idle', 'idle'],
      ),
    ];
    for (final (event, act, expected) in table) {
      for (final from in _From.values) {
        final to = expected[from.index];
        test('$event: ${from.name} to $to', () async {
          final d = await _at(from);
          expect(_nameOf(d.preview.value), from.name);
          await act(d);
          final name = _nameOf(d.preview.value);
          expect(name, to == '-' ? from.name : to);
          if (name == 'idle' || name == 'chosen') await d.expectNothingHeld();
          d.preview.dispose();
          await d.preview.released;
          await d.expectNothingHeld();
        });
      }
    }
  });

  test('a step that sends the video as it is shows nothing', () {
    final d = _Driver()..choose();
    expect(d.preview.value, const QualityPreviewPhase$Chosen());
    // The highest step of an ordinary bitrate: its samples are copied.
    d.video.tools.describe(
      const SourceVideo(
        dimensions: MediaDimensions(1920, 1080),
        duration: Duration(seconds: 60),
        codec: SourceCodec.h264,
        videoBitrate: 2000000,
        frameRate: 25,
      ),
    );
    d.choose(d.video.value.quality.steps.length - 1);
    expect(d.video.value.output.compression.passthrough, isTrue);
    expect(d.preview.value, const QualityPreviewPhase$Idle());
  });

  test('a choice made outside of the steps shows nothing', () {
    final d = _Driver()..video.tools.closeQuality();
    d.choose();
    expect(d.preview.value, const QualityPreviewPhase$Idle());
    // Once the steps open, it is seen.
    d.video.tools.openQuality();
    expect(d.preview.value, const QualityPreviewPhase$Chosen());
    d.preview.dispose();
  });

  group('where the steps are opened and closed', () {
    for (final (on, policy, playsItself) in [
      ('Android', VideoEditPolicy.$Android, false),
      ('iOS', VideoEditPolicy.$IOS, true),
    ]) {
      bool plays(_Driver d) => d.original.state.value.playing;
      bool waits(_Driver d) => switch (d.video.value.phase) {
        VideoEditPhase$ChoosingQuality(:final isWaiting) => isWaiting,
        _ => false,
      };

      /// A minute that played as the steps were opened.
      _Driver opened({FakeVideoEffectChain? effects}) {
        final d = _Driver(policy: policy, isQuiet: false, effects: effects);
        d.video.tools.closeQuality();
        d.original
          ..seekTo(_s * 10)
          ..play();
        expect(d.video.tools.openQuality(), isTrue);
        return d;
      }

      test('$on: the video stands at once, the step it has is made, and it '
          'does not play by hand before it shows', () async {
        final d = opened();
        expect(plays(d), isFalse);
        expect(waits(d), isTrue);
        expect(d.preview.value, const QualityPreviewPhase$Chosen());
        d.begin();
        d.video.tools.togglePlay();
        expect(plays(d), isFalse);
        await d.make();
        d.video.tools.togglePlay();
        expect(plays(d), isFalse);
        d.pass(_ms * 200);
        expect(d.isShowing, isTrue);
        expect(waits(d), isFalse);
        expect(plays(d), playsItself);
        expect(d.original.position, greaterThanOrEqualTo(_s * 10));
        expect(d.original.position, lessThan(_s * 11));
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: another step stops it again, and closing them leaves the '
          'original standing', () async {
        final d = opened()..begin();
        await d.make();
        d.pass(_ms * 200);
        if (!playsItself) d.video.tools.togglePlay();
        d.pass(_s);
        expect(plays(d), isTrue);
        expect(d.excerpt.state.value.playing, isTrue);
        d.choose(d.video.value.quality.step.index == 0 ? 1 : 0);
        expect(plays(d), isFalse);
        expect(waits(d), isTrue);
        d.begin();
        await d.make();
        d.pass(_ms * 200);
        expect(d.isShowing, isTrue);
        d.video.tools.closeQuality();
        expect(plays(d), isFalse);
        expect(waits(d), isFalse);
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: one that cannot be made gives the video back', () async {
        final d = opened()..begin();
        for (var i = 0; i < 2; i++) {
          d.excerpts.last.fail();
          await pumpEventQueue();
        }
        expect(waits(d), isFalse);
        d.video.tools.togglePlay();
        expect(plays(d), isTrue);
        d.preview.dispose();
      });

      test('$on: the frame it stands on is seen first, and the excerpt takes '
          'its place', () async {
        final d = opened()..begin();
        expect(d.excerpts.made, hasLength(1));
        expect(d.range.duration, _ms * 160);
        // Within the frame it stands on, which a player opens on.
        expect(d.range.start, _s * 10 + _ms * 10);
        await d.makeStill();
        expect(d.excerpt.position, Duration.zero, reason: 'without a seek');
        expect(d.isStillShown, isTrue);
        expect(waits(d), isFalse);
        expect(plays(d), isFalse);
        expect(d.excerpts.made, hasLength(2));
        expect(d.range.duration, policy.previewLength);
        await d.make();
        expect(d.isStillShown, isTrue);
        d.pass(_ms * 200);
        expect(d.isShowing, isTrue);
        expect(d.preview.value.still, isNull);
        await pumpEventQueue();
        expect(d.excerpts.held, hasLength(1));
        expect(d.open, hasLength(1));
        expect(plays(d), playsItself);
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: the frame is made once the video that was paused tells '
          'which it is', () async {
        final d = opened(effects: FakeVideoEffectChain());
        d.original
          ..play()
          ..advance(_ms * 40)
          ..land()
          ..holdsPicture = true
          ..pause();
        expect(d.original.standingAt.value, isNull);
        d
          ..begin()
          ..begin()
          ..pass(_ms * 100);
        expect(d.excerpts.made, isEmpty);
        expect(waits(d), isTrue);
        d.original.land();
        d.pass(_ms * 25);
        expect(d.excerpts.made, hasLength(1));
        final stands = d.original.standingAt.value!;
        expect(d.range.start, stands + _ms * 10);
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: a video that never tells its frame is not waited for '
          'long', () async {
        final d = opened(effects: FakeVideoEffectChain());
        d.original
          ..play()
          ..land()
          ..holdsPicture = true
          ..pause();
        d
          ..begin()
          ..pass(_ms * 200);
        expect(d.excerpts.made, isEmpty);
        d.pass(_ms * 100);
        expect(d.excerpts.made, hasLength(1));
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: told to play on the frame, it waits for the excerpt and '
          'plays', () async {
        final d = opened()..begin();
        await d.makeStill();
        for (var i = 0; i < 5; i++) {
          d.video.tools.togglePlay();
        }
        expect(plays(d), isFalse);
        expect(waits(d), isTrue);
        await d.make();
        d.pass(_ms * 200);
        expect(d.isShowing, isTrue);
        expect(plays(d), isTrue);
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: a step seen before is not made again', () async {
        final d = opened()..begin();
        await d.make();
        d.pass(_ms * 200);
        d
          ..choose(1)
          ..begin();
        await d.make();
        d.pass(_ms * 200);
        d
          ..choose()
          ..begin();
        await d.make();
        d.pass(_ms * 200);
        final made = d.excerpts.made.length;
        for (final step in [1, 0, 1]) {
          d.choose(step);
          expect(waits(d), isTrue);
          d.begin();
          await pumpEventQueue();
          d.pass(_ms * 200);
          expect(d.isShowing, isTrue);
        }
        expect(d.excerpts.made, hasLength(made));
        d.video.tools.closeQuality();
        await d.expectNothingHeld();
        d.preview.dispose();
      });

      test('$on: the frame goes when the video is moved from it', () async {
        final d = opened()..begin();
        await d.makeStill();
        d.original.seekTo(_s * 11);
        d.pass(_ms * 50);
        expect(d.preview.value.still, isNull);
        expect(waits(d), isTrue);
        await d.make();
        d.pass(_ms * 200);
        expect(d.isShowing, isTrue);
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      for (final stage in ['making', 'aiming', 'showing']) {
        test('$on: moved past the range while $stage, it is seen from '
            'there', () async {
          final d = opened()..begin();
          if (stage != 'making') await d.make();
          if (stage == 'showing') d.pass(_ms * 200);
          expect(_nameOf(d.preview.value), stage);
          if (d.original.state.value.playing) d.video.tools.togglePlay();
          d.original.seekTo(_s * 40);
          if (stage == 'making') await d.make();
          d.pass(_ms * 100);
          await d.make();
          d.pass(_ms * 200);
          expect(d.isShowing, isTrue);
          expect(d.range.start, lessThanOrEqualTo(_s * 40));
          expect(d.range.end, greaterThan(_s * 40));
          // What is given back goes a moment later.
          await pumpEventQueue();
          expect(d.excerpts.held, hasLength(1));
          d.preview.dispose();
          await d.expectNothingHeld();
        });
      }

      test('$on: a frame that cannot be made leaves the excerpt', () async {
        final d = opened()..begin();
        d.excerpts.last.fail();
        await pumpEventQueue();
        expect(d.excerpts.made, hasLength(2));
        await d.make();
        d.pass(_ms * 200);
        expect(d.isShowing, isTrue);
        d.preview.dispose();
        await d.expectNothingHeld();
      });

      test('$on: closed on the frame, or before it, nothing is left', () async {
        for (final isMade in [true, false]) {
          final d = opened()..begin();
          if (isMade) await d.makeStill();
          d.video.tools.closeQuality();
          expect(d.preview.value, const QualityPreviewPhase$Idle());
          await d.expectNothingHeld();
          expect(d.excerpts.made, hasLength(isMade ? 2 : 1));
          d.preview.dispose();
        }
      });

      for (var seed = 0; seed < 10; seed++) {
        test('$on: once it shows the original never comes back, however its '
            'player starts, $seed', () async {
          final random = math.Random(seed);
          final d = opened()
            ..startups = [
              for (var i = 0; i < 40; i++) _ms * (20 + random.nextInt(700)),
            ]
            ..begin();
          await d.make();
          d.pass(_ms * 200);
          expect(d.isShowing, isTrue);
          d.phases.clear();
          if (!playsItself) d.video.tools.togglePlay();
          for (var i = 0; i < 4; i++) {
            d.pass(_s * 4);
            d.video.tools.togglePlay();
            d.pass(_ms * 300);
            expect(d.excerpt.state.value.playing, isFalse);
            d.video.tools.togglePlay();
          }
          expect(d.phases, isEmpty);
          d.preview.dispose();
          await d.expectNothingHeld();
        });
      }
    }

    test(
      'a step that sends the video as it is plays by itself on iOS alone',
      () {
        for (final (policy, plays) in [
          (VideoEditPolicy.$Android, false),
          (VideoEditPolicy.$IOS, true),
        ]) {
          final d = _Driver(policy: policy);
          d.video.tools.describe(
            const SourceVideo(
              dimensions: MediaDimensions(1920, 1080),
              duration: Duration(seconds: 60),
              codec: SourceCodec.h264,
              videoBitrate: 2000000,
              frameRate: 25,
            ),
          );
          d
            ..choose()
            ..choose(d.video.value.quality.steps.length - 1);
          expect(d.video.value.output.compression.passthrough, isTrue);
          expect(d.preview.value, const QualityPreviewPhase$Idle());
          expect(d.original.state.value.playing, plays);
          d.preview.dispose();
        }
      },
    );
  });

  test('without a length it stays idle', () {
    final d = _Driver(
      policy: VideoEditPolicy.$Android.copyWith(withoutPreview: true),
    )..choose();
    expect(d.phases, isEmpty);
  });

  test('a burst of choices makes one excerpt, of the last', () async {
    final d = _Driver();
    for (var round = 0; round < 5; round++) {
      [0, 2, 1].forEach(d.choose);
    }
    d
      ..begin()
      ..begin();
    expect(d.excerpts.made, hasLength(1));
    expect(
      d.excerpts.last.edits.settings.videoStep,
      d.video.value.quality.step,
    );
    await d.make();
    expect(d.players, hasLength(1));
    d.preview.dispose();
  });

  group('the range', () {
    VideoTrim rangeAt(double seconds, {double length = 60, VideoPart? part}) {
      final d = _Driver(duration: VideoDriver.at(length), part: part);
      d.original.seekTo(VideoDriver.at(seconds));
      d
        ..choose()
        ..begin();
      return d.range;
    }

    // 25 frames a second: from the middle of the frame before.
    for (final (name, range, expected) in [
      ('from where it stands', () => rangeAt(20), (19.98, 24.98)),
      ('inside a frame, from that', () => rangeAt(20.03), (19.98, 24.98)),
      ('from the start', () => rangeAt(0), (0.0, 5.0)),
      ('near the end, the last there are', () => rangeAt(58), (55.0, 60.0)),
      ('a short video, whole', () => rangeAt(2, length: 4), (0.0, 4.0)),
      (
        'inside the trim',
        () => rangeAt(12, part: VideoPart(trim: VideoDriver.trim(10, 13))),
        (10.0, 13.0),
      ),
    ]) {
      test(name, () {
        final VideoTrim(:start, :end) = range();
        expect((
          VideoDriver.seconds(start),
          VideoDriver.seconds(end),
        ), expected);
      });
    }
  });

  group('is shown on the frame of the original', () {
    for (final seconds in [0.0, 0.04, 7.0, 7.03, 20.5, 58.0, 59.96, 60.0]) {
      test('standing at $seconds s', () async {
        final d = _Driver();
        d.original.seekTo(VideoDriver.at(seconds));
        d
          ..choose()
          ..begin();
        await d.make();
        d.pass(_ms * 300);
        expect(d.isShowing, isTrue);
        // The excerpt's frames begin at its start, whichever way they are
        // sampled.
        final shows = d.range.start + d.excerpt.position;
        final frame = d.original.standingAt.value!;
        expect(shows, greaterThanOrEqualTo(frame));
        expect(shows, lessThan(frame + _ms * 60));
        d.preview.dispose();
      });
    }

    for (final startup in [0, 40, 90, 160]) {
      test('playing, with a player that starts in $startup ms', () async {
        final d = _Driver()..startup = _ms * startup;
        d.original
          ..seekTo(_s * 10)
          ..play();
        d
          ..choose()
          ..begin();
        d.pass(_ms * 700);
        await d.make();
        d.phases.clear();
        for (var i = 0; i < 100 && !d.isShowing; i++) {
          d.pass(_ms * 25);
        }
        expect(d.isShowing, isTrue);
        expect(d.gap.abs(), lessThanOrEqualTo(_ms * 40));
        d.pass(_s);
        expect(d.isShowing, isTrue, reason: 'and stays');
        expect(d.phases, hasLength(1));
        d.preview.dispose();
      });
    }

    test('playing, with a player that starts now sooner, now later', () async {
      final d = _Driver()..startups = [_ms * 190, _ms * 120];
      d.choose();
      d.begin();
      d.original.play();
      await d.make();
      for (var i = 0; i < 100 && !d.isShowing; i++) {
        d.pass(_ms * 50);
      }
      expect(d.isShowing, isTrue);
      expect(d.gap.abs(), lessThanOrEqualTo(_ms * 40));
    });

    // However uneven the starts are: a picture a few frames beside the
    // original says more of the quality than none.
    for (var seed = 0; seed < 40; seed++) {
      test('playing, with a player that starts as it likes, $seed', () async {
        final random = math.Random(seed);
        final d = _Driver(policy: VideoEditPolicy.$IOS)
          ..startups = [
            for (var i = 0; i < 40; i++) _ms * (20 + random.nextInt(230)),
          ]
          ..original.play();
        d
          ..choose()
          ..begin();
        await d.make();
        for (var i = 0; i < 240 && !d.isShowing; i++) {
          d.pass(_ms * 25);
        }
        expect(d.isShowing, isTrue);
        expect(d.gap.abs(), lessThanOrEqualTo(_ms * 125));
        d.preview.dispose();
        await d.expectNothingHeld();
      });
    }

    for (final startup in [350, 500, 800]) {
      test('playing, with a slow player that needs $startup ms', () async {
        final d = _Driver()
          ..startup = _ms * startup
          ..original.play();
        d
          ..choose()
          ..begin();
        await d.make();
        for (var i = 0; i < 400 && !d.isShowing; i++) {
          d.pass(_ms * 25);
        }
        expect(d.isShowing, isTrue);
        expect(d.gap.abs(), lessThanOrEqualTo(_ms * 60));
        d.preview.dispose();
      });
    }

    test('one that is never there is given up without a word', () async {
      final d = _Driver(isSlow: true)
        ..choose()
        ..begin();
      await d.make();
      d.pass(_s * 7);
      expect(d.preview.value, const QualityPreviewPhase$Idle());
      await d.expectNothingHeld();
    });
  });

  group('shown', () {
    Future<_Driver> shown({
      bool playing = false,
      VideoEditPolicy policy = VideoEditPolicy.$Android,
    }) async {
      final d = _Driver(policy: policy);
      d.original.seekTo(_s * 10);
      if (playing) d.original.play();
      d
        ..choose()
        ..begin();
      await d.make();
      for (var i = 0; i < 40 && !d.isShowing; i++) {
        d.pass(_ms * 25);
      }
      expect(d.isShowing, isTrue);
      return d;
    }

    test('follows a pause and a start, and stays', () async {
      final d = await shown(playing: true);
      d.original.pause();
      d.pass(_ms * 100);
      expect(d.excerpt.state.value.playing, isFalse);
      expect(d.gap.abs(), lessThan(_ms * 60));
      d.original.play();
      d.pass(_ms * 500);
      expect(d.excerpt.state.value.playing, isTrue);
      expect(d.gap.abs(), lessThan(_ms * 60));
      expect(d.isShowing, isTrue);
      d.preview.dispose();
    });

    test('where the steps are always at hand it goes when the original plays '
        'past the range, before it ends', () async {
      final d = await shown(playing: true, policy: VideoEditPolicy.$Desktop);
      for (var i = 0; i < 2000 && d.isShowing; i++) {
        d.pass(_ms * 10);
      }
      expect(d.preview.value, const QualityPreviewPhase$Idle());
      expect(d.original.position, lessThan(d.range.end));
      expect(d.original.position, greaterThan(d.range.end - _ms * 250));
      expect(d.original.state.value.playing, isTrue);
      await d.expectNothingHeld();
    });

    for (final (name, policy, duration) in [
      ('of a part of the video', VideoEditPolicy.$Android, 60),
      ('of all of it', VideoEditPolicy.$Android, 4),
      ('of all of it, steps at hand', VideoEditPolicy.$Desktop, 4),
    ]) {
      for (final startup in [0, 80]) {
        test(
          '$name stays, round after round, starting in $startup ms',
          () async {
            final d = _Driver(policy: policy, duration: _s * duration)
              ..startup = _ms * startup
              ..original.play();
            d
              ..choose()
              ..begin();
            await d.make();
            while (!d.isShowing) {
              d.pass(_ms * 25);
            }
            d.phases.clear();
            for (var i = 0; i < 20 * 40; i++) {
              d.pass(_ms * 25);
              expect(d.original.position, lessThanOrEqualTo(d.range.end));
            }
            expect(d.isShowing, isTrue);
            expect(d.phases, isEmpty, reason: 'never the original in between');
            d.preview.dispose();
            await d.expectNothingHeld();
          },
        );
      }
    }

    test('one that took longer to make than its range lasts is met', () async {
      final d = _Driver()
        ..original.play()
        ..choose()
        ..begin();
      d.pass(_s * 8);
      await d.make();
      d.pass(_s * 6);
      expect(d.isShowing, isTrue);
      expect(d.gap.abs(), lessThan(_ms * 60));
      d.preview.dispose();
    });

    test('once the steps are closed the original plays on past the range, '
        'inside of the cut', () async {
      final d = _Driver(part: VideoPart(trim: VideoDriver.trim(10, 30)))
        ..original.play();
      d.original.seekTo(_s * 12);
      d
        ..choose()
        ..begin();
      await d.make();
      d.pass(_s * 12);
      expect(d.original.position, lessThan(_s * 18));
      final last = d.range.end;
      d.video.tools.closeQuality();
      d.pass(_s * 6);
      expect(d.original.position, greaterThan(last));
      d.pass(_s * 20);
      expect(d.original.position, greaterThanOrEqualTo(_s * 10));
      expect(d.original.position, lessThanOrEqualTo(_s * 30));
      await d.expectNothingHeld();
    });

    // The original comes to its loop's end while the excerpt is brought to it.
    for (final left in [0, 60, 130, 200, 350, 450, 600, 900]) {
      test('of all that plays shows in the next round when it is made $left ms '
          'before the end', () async {
        final d = _Driver(duration: _s * 4)
          ..startup = _ms * 150
          ..original.play();
        d.original.seekTo(_s * 4 - _ms * left);
        d
          ..choose()
          ..begin();
        await d.make();
        for (var i = 0; i < 100 && !d.isShowing; i++) {
          d.pass(_ms * 25);
        }
        expect(d.isShowing, isTrue);
        expect(d.gap.abs(), lessThan(_ms * 60));
        d.preview.dispose();
        await d.expectNothingHeld();
      });
    }

    // A player may set its clock right after it turned round.
    for (final ran in [100, 300, 500, 650, 900]) {
      test(
        'meets an original that falls back $ran ms after its turn',
        () async {
          final d = _Driver(policy: VideoEditPolicy.$IOS, duration: _s * 12)
            ..startup = _ms * 150
            ..original.play();
          d.original.seekTo(_s * 12 - _ms * 700);
          d
            ..choose()
            ..begin();
          await d.make();
          while (d.original.position > _s) {
            d.pass(_ms * 5);
          }
          d.pass(_ms * ran);
          d.original.seekTo(Duration.zero);
          d
            ..stall = _ms * 200
            ..pass(_s * 3);
          expect(d.isShowing, isTrue);
          expect(d.gap.abs(), lessThan(_ms * 60));
          d.preview.dispose();
          await d.expectNothingHeld();
        },
      );
    }

    test('of a part of what plays is given up at its end where the steps are '
        'always at hand', () async {
      final d = _Driver(policy: VideoEditPolicy.$Desktop);
      d.original.play();
      d
        ..choose()
        ..begin();
      d.original.seekTo(d.range.end - _ms * 200);
      await d.make();
      d.pass(_s * 2);
      expect(d.preview.value, const QualityPreviewPhase$Idle());
      expect(d.phases.whereType<QualityPreviewPhase$Showing>(), isEmpty);
      await d.expectNothingHeld();
    });

    test('is moved with the original, over which it goes meanwhile', () async {
      final d = await shown();
      d.phases.clear();
      d.original.seekTo(_s * 12);
      d.pass(_ms * 400);
      expect(d.phases.map(_nameOf), ['aiming', 'showing']);
      expect(d.gap.abs(), lessThan(_ms * 60));
      d.preview.dispose();
    });

    for (final (name, policy, phases) in [
      ('in its place', _playingOn, <String>[]),
      (
        'under the original where the steps are always at hand',
        VideoEditPolicy.$Desktop,
        ['aiming', 'showing'],
      ),
    ]) {
      test('is brought back when it falls behind, $name', () async {
        final d = await shown(playing: true, policy: policy);
        d.phases.clear();
        d.pass(_ms * 200);
        d.excerpt.seekTo(Duration.zero);
        d.pass(_s);
        expect(d.phases.map(_nameOf), phases);
        expect(d.gap.abs(), lessThan(_ms * 60));
        d.preview.dispose();
      });
    }
  });

  test('an excerpt that is made after all is not opened', () async {
    final d = _Driver()
      ..choose()
      ..begin();
    final late = d.excerpts.last..complete();
    d.preview.stop();
    await pumpEventQueue();
    expect(late.isReleased, isTrue);
    expect(d.players, isEmpty);
  });

  test('disposed of, it says and holds nothing', () async {
    final d = await _at(_From.showing);
    d.phases.clear();
    d.preview
      ..dispose()
      ..dispose();
    await d.preview.released;
    d.choose(1);
    d.pass(_s);
    await d.expectNothingHeld();
    expect(d.phases.map(_nameOf), ['idle']);
    expect(d.preview, isA<Listenable>());
  });

  group('where the steps are always at hand', () {
    Future<_Driver> shown() async {
      final d = _Driver(policy: VideoEditPolicy.$Desktop)
        ..video.tools.closeQuality()
        ..choose()
        ..begin();
      await d.make();
      d.pass(_s);
      return d;
    }

    test('a choice shows with nothing opened', () async {
      final d = await shown();
      expect(d.video.value.phase, const VideoEditPhase$Idle());
      expect(d.isShowing, isTrue);
      d.preview.dispose();
      await d.expectNothingHeld();
    });

    test('a held handle and a mute show the original', () async {
      for (final act in <void Function(_Driver d)>[
        (d) => d.video.tools.moveHandle(VideoHandle.end, _s * 8),
        (d) => d.video.tools.toggleMute(),
      ]) {
        final d = await shown();
        expect(d.isShowing, isTrue);
        act(d);
        expect(d.preview.value, const QualityPreviewPhase$Idle());
        d.preview.dispose();
        await d.expectNothingHeld();
      }
    });
  });
}
