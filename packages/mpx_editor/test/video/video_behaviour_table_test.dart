import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

import 'video_driver.dart';

/// The columns of the behaviour table.
enum _On {
  android(EditPlatform.android),
  iOS(EditPlatform.iOS),
  macOS(EditPlatform.macOS),
  desktop(EditPlatform.desktop),
  web(EditPlatform.web);

  const _On(this.platform);

  final EditPlatform platform;

  VideoEditPolicy? get policy => VideoEditPolicy.forEnvironment(
    EditEnvironment(
      platform: platform,
      width: EditWidthClass.narrow,
      input: EditInputClass.touch,
    ),
  );
}

/// One row: what a trigger gives where a video is edited. macOS is as iOS
/// unless [macOS] says otherwise.
void _row<T>(
  String trigger, {
  required T android,
  required T iOS,
  required T Function(VideoEditPolicy policy) read,
  T? macOS,
}) {
  for (final (on, expected) in [
    (_On.android, android),
    (_On.iOS, iOS),
    (_On.macOS, macOS ?? iOS),
  ]) {
    test('$trigger: ${on.name}', () => expect(read(on.policy!), expected));
  }
}

const _limitsOfAvatar = VideoEditLimits(
  maxDuration: Duration(milliseconds: 9600),
  alwaysMuted: true,
  hasAvatarStart: true,
);
const _limitsOfSticker = VideoEditLimits(
  minDuration: Duration(milliseconds: 800),
  maxDuration: Duration(seconds: 3),
);

VideoDriver _kept(VideoEditPolicy policy, double start, double end) =>
    VideoDriver(
      policy: policy,
      part: VideoPart(trim: VideoDriver.trim(start, end)),
    );

/// What a press at [x] holds. The playhead is out of the way, at the end.
VideoHandle? _heldAt(VideoDriver driver, double x) {
  driver.surface.seekTo(driver.value.range.end);
  driver.tools.pointerDown(1, x);
  return switch (driver.value.phase) {
    VideoEditPhase$Dragging(:final handle) => handle,
    _ => null,
  };
}

void main() {
  test('no tools where a video goes unedited', () {
    expect(
      [
        for (final on in _On.values)
          if (on.policy == null) on,
      ],
      [_On.desktop, _On.web],
    );
  });

  // --- Trim ---

  _row(
    'the shortest a trim leaves (one frame at least)',
    android: (0.0, 0.04),
    iOS: (0.0, 1.0),
    // 15 points of the strip.
    macOS: (0.0, 1.5),
    read: (policy) => (VideoDriver(policy: policy)..drag(60, 0)).range,
  );
  _row(
    'the same from the other end',
    android: (59.96, 60.0),
    iOS: (59.0, 60.0),
    macOS: (58.5, 60.0),
    read: (policy) => (VideoDriver(policy: policy)..drag(0, 62)).range,
  );
  _row(
    'can a video of 0.9, 1.2, 1.5 and 5 s be trimmed',
    android: [true, true, true, true],
    iOS: [false, false, true, true],
    read: (policy) => [
      for (final seconds in [0.9, 1.2, 1.5, 5.0])
        VideoDriver(
          policy: policy,
          duration: VideoDriver.at(seconds),
        ).value.canTrim,
    ],
  );
  _row(
    'attach opens whole',
    android: (0.0, 60.0),
    iOS: (0.0, 60.0),
    read: (policy) => VideoDriver(policy: policy).range,
  );
  _row(
    'an avatar opens at its longest, and stays there',
    android: ((0.0, 9.6), (10.4, 20.0)),
    iOS: ((0.0, 9.6), (10.4, 20.0)),
    read: (policy) {
      final driver = VideoDriver(policy: policy, limits: _limitsOfAvatar);
      final opened = driver.range;
      driver.drag(9.6, 20);
      return (opened, driver.range);
    },
  );
  _row(
    'a sticker has the shortest of its own',
    android: ((0.0, 3.0), (0.0, 0.8)),
    iOS: ((0.0, 3.0), (0.0, 0.8)),
    macOS: ((0.0, 3.0), (0.0, 1.5)),
    read: (policy) {
      final driver = VideoDriver(policy: policy, limits: _limitsOfSticker);
      final opened = driver.range;
      driver.drag(3, 0);
      return (opened, driver.range);
    },
  );

  // --- What a press takes ---

  // The kept part is from 20 s to 40 s: from x 300 to x 500.
  _row(
    'a press at x 276, 277, 312, 313, 400, 487, 488, 523 and 524',
    android: <VideoHandle?>[
      null,
      null,
      VideoHandle.start,
      VideoHandle.start,
      VideoHandle.play,
      VideoHandle.end,
      VideoHandle.end,
      null,
      null,
    ],
    iOS: <VideoHandle?>[
      null,
      null,
      VideoHandle.start,
      VideoHandle.start,
      VideoHandle.play,
      VideoHandle.end,
      VideoHandle.end,
      null,
      null,
    ],
    macOS: <VideoHandle?>[
      VideoHandle.range,
      VideoHandle.start,
      VideoHandle.start,
      VideoHandle.play,
      VideoHandle.play,
      VideoHandle.play,
      VideoHandle.end,
      VideoHandle.end,
      VideoHandle.range,
    ],
    read: (policy) => [
      for (final x in [276, 277, 312, 313, 400, 487, 488, 523, 524])
        _heldAt(_kept(policy, 20, 40), x.toDouble()),
    ],
  );
  _row(
    'the same with a kept part of 3 s: the handles leave its middle third',
    android: <VideoHandle?>[
      VideoHandle.start,
      VideoHandle.start,
      VideoHandle.end,
    ],
    iOS: <VideoHandle?>[VideoHandle.start, VideoHandle.start, VideoHandle.end],
    macOS: <VideoHandle?>[VideoHandle.start, VideoHandle.play, VideoHandle.end],
    read: (policy) => [
      for (final x in [309.0, 315.0, 321.0]) _heldAt(_kept(policy, 20, 23), x),
    ],
  );
  _row(
    'a press beside a kept part of 20 s, at 55 s, and a drag on to 25 s',
    android: [(20.0, 40.0), (20.0, 40.0)],
    iOS: [(20.0, 40.0), (20.0, 40.0)],
    macOS: [(40.0, 60.0), (15.0, 35.0)],
    read: (policy) {
      final driver = _kept(policy, 20, 40)..hold(55, 55);
      final pressed = driver.range;
      driver.tools
        ..pointerMove(1, driver.xAt(25))
        ..pointerUp(1);
      return [pressed, driver.range];
    },
  );
  _row(
    'the play handle dragged to 30 s, where the host has covers: the cover',
    android: null,
    iOS: null,
    macOS: 30,
    read: (policy) {
      final driver = VideoDriver(
        policy: policy,
        limits: const VideoEditLimits(hasCover: true),
      )..drag(10, 30);
      return switch (driver.value.part?.cover) {
        VideoCover$Frame(:final time) => VideoDriver.seconds(time),
        _ => null,
      };
    },
  );
  _row(
    'the least a drag leaves of an hour, in points',
    android: 0,
    iOS: 0,
    macOS: 15,
    read: (policy) {
      final driver = VideoDriver(
        policy: policy,
        duration: const Duration(hours: 1),
      )..drag(3600, 0);
      final VideoTrim(:start, :end) = driver.value.range;
      return (driver.tools.xOf(end)! - driver.tools.xOf(start)!).round();
    },
  );
  _row(
    'a step is chosen without opening the steps, and shown',
    android: [true, false],
    iOS: [true, false],
    macOS: [true, true],
    read: (policy) {
      final driver = VideoDriver(policy: policy);
      final preview = VideoQualityPreview(
        video: driver.tools,
        path: 'video.mp4',
        excerpts: FakeVideoExcerpts(),
        open: (_) => throw UnimplementedError(),
      );
      driver.tools.selectStep(driver.value.quality.steps.first);
      final result = [
        driver.value.quality.step == driver.value.quality.steps.first,
        preview.value is QualityPreviewPhase$Chosen,
      ];
      preview.dispose();
      return result;
    },
  );

  // --- Quality ---

  _row(
    'how much is shown in a chosen quality',
    android: const Duration(seconds: 5),
    iOS: const Duration(seconds: 15),
    read: (policy) => policy.previewLength,
  );

  // --- Seeks ---

  _row(
    'seeks for six moves in 100 ms, then the last one',
    android: [
      [30.0, 31.0, 32.0, 33.0, 34.0, 35.0],
      [30.0, 31.0, 32.0, 33.0, 34.0, 35.0],
    ],
    iOS: [
      [30.0, 31.0, 32.0, 33.0, 34.0, 35.0],
      [30.0, 31.0, 32.0, 33.0, 34.0, 35.0],
    ],
    macOS: [
      [30.0],
      [30.0],
    ],
    read: (policy) {
      final driver = VideoDriver(policy: policy);
      List<double> seeks() => [
        for (final seek in driver.surface.seeks) VideoDriver.seconds(seek),
      ];
      driver.tools.pointerDown(1, driver.xAt(30));
      for (var second = 31; second <= 35; second++) {
        driver.tools.pointerMove(1, driver.xAt(second.toDouble()));
      }
      final during = seeks();
      driver.timers.elapse(const Duration(milliseconds: 100));
      return [during, seeks()];
    },
  );

  // --- Zoom ---

  _row(
    'the strip after a handle was held still for 0.25 s, and let go',
    android: (false, false),
    iOS: (true, false),
    macOS: (false, false),
    read: (policy) {
      final driver = VideoDriver(policy: policy)..hold(60, 30);
      driver.timers.elapse(const Duration(milliseconds: 250));
      final held = driver.value.isZoomedIn(driver.surface.duration);
      driver.tools.pointerUp(1);
      return (held, driver.value.isZoomedIn(driver.surface.duration));
    },
  );

  // --- Quality ---

  List<int> sides(List<CompressionPreset> steps) => [
    for (final step in steps) step.maxSide,
  ];
  VideoQuality qualityOf(
    VideoEditPolicy policy,
    int longSide, {
    int? sourceBytes,
  }) => VideoDriver(
    policy: policy,
    size: MediaDimensions(longSide, longSide * 9 ~/ 16),
    sourceBytes: sourceBytes,
  ).value.quality;

  _row(
    'the steps for long sides of 3840, 1281, 1280, 855, 854, 641, 640, 320',
    android: [
      [480, 854, 1280, 1920],
      [480, 854, 1280, 1920],
      [480, 854, 1280],
      [480, 854, 1280],
      [480, 854],
      [480, 854],
      // One step keeps the size it has.
      [854],
      [480],
    ],
    iOS: [
      [480, 640, 848, 1280, 1920],
      [480, 640, 848, 1280, 1920],
      [480, 640, 848, 1280],
      [480, 640, 848, 1280],
      [480, 640, 848, 1280],
      [480, 640, 848],
      [480, 640],
      [480],
    ],
    read: (policy) => [
      for (final side in [3840, 1281, 1280, 855, 854, 641, 640, 320])
        sides(qualityOf(policy, side).steps),
    ],
  );
  _row(
    'the default for 3840, 1280, 720 and 320',
    android: [1280, 1280, 854, 480],
    iOS: [848, 848, 848, 480],
    read: (policy) => [
      for (final side in [3840, 1280, 720, 320])
        qualityOf(policy, side).step.maxSide,
    ],
  );
  _row(
    'the default for a file of 1000 MiB, and one byte more',
    android: [1280, 1920],
    iOS: [848, 848],
    read: (policy) => [
      for (final bytes in [1000 * 1024 * 1024, 1000 * 1024 * 1024 + 1])
        qualityOf(policy, 1920, sourceBytes: bytes).step.maxSide,
    ],
  );
  _row(
    'the bitrate of each step for 16:9',
    android: [750000, 1000000, 2600000, 6800000],
    iOS: [400000, 700000, 1600000, 3000000, 6600000],
    read: (policy) => [
      for (final step in qualityOf(policy, 1920).steps)
        VideoDriver(
          policy: policy,
          settings: ExportSettings(videoStep: step),
        ).value.output.compression.videoBitrate,
    ],
  );
  _row(
    'one step only is a hint, not a choice',
    android: (VideoQualityAccess.lowSource, false),
    iOS: (VideoQualityAccess.lowSource, false),
    read: (policy) {
      final driver = VideoDriver(
        policy: policy,
        size: const MediaDimensions(320, 180),
      );
      return (driver.value.quality.access, driver.tools.openQuality());
    },
  );

  // --- Mute and cover ---

  _row(
    'mute turns the quality off, and back on',
    android: [VideoQualityAccess.muted, VideoQualityAccess.open],
    iOS: [VideoQualityAccess.muted, VideoQualityAccess.open],
    read: (policy) {
      final driver = VideoDriver(policy: policy);
      return [
        for (var i = 0; i < 2; i++)
          (driver..tools.toggleMute()).value.quality.access,
      ];
    },
  );
  _row(
    'a cover from 20 s on, where the host has covers',
    android: [false, true, false],
    iOS: [false, true, false],
    macOS: [true, true, false],
    read: (policy) => [
      for (final (seconds, hasCover) in [
        (19.9, true),
        (20.0, true),
        (60.0, false),
      ])
        VideoDriver(
          policy: policy,
          duration: VideoDriver.at(seconds),
          limits: VideoEditLimits(hasCover: hasCover),
        ).value.canCover,
    ],
  );
}
