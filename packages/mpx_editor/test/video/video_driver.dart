import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// A video under its tools, with the time of its timers in the test's hands.
///
/// The strip lies from x 100 to x 700, so 10 logical pixels are 1 s of the
/// default minute.
final class VideoDriver {
  VideoDriver({
    VideoEditPolicy policy = VideoEditPolicy.$Android,
    VideoEditLimits limits = const VideoEditLimits(),
    Duration duration = const Duration(seconds: 60),
    MediaDimensions size = const MediaDimensions(1920, 1080),
    int? bitrate = 8000000,
    int? sourceBytes,
    bool hasAudio = true,
    VideoPart? part,
    ExportSettings settings = const ExportSettings(),
    EditorMemory? memory,
    bool isLaidOut = true,
    FakeVideoEffectChain? effects,
  }) : surface = FakeVideoSurface(
         size: size,
         duration: duration,
         effects: effects,
       )..open() {
    tools = VideoEditController(
      surface: surface,
      source: SourceVideo(
        dimensions: size,
        duration: duration,
        codec: SourceCodec.h264,
        videoBitrate: bitrate,
        frameRate: 25,
        hasAudio: hasAudio,
      ),
      sourceBytes: sourceBytes,
      policy: policy,
      limits: limits,
      part: part,
      settings: settings,
      memory: memory,
      startTimer: timers.start,
    )..addEventListener(events.add);
    if (isLaidOut) tools.layout(track);
  }

  static const Rect track = Rect.fromLTWH(100, 0, 600, 38);

  final FakeVideoSurface surface;
  final ManualTimers timers = ManualTimers();
  final List<VideoEditEvent> events = [];
  late final VideoEditController tools;

  VideoEditState get value => tools.value;

  /// The kept range in seconds.
  (double, double) get range =>
      (seconds(value.range.start), seconds(value.range.end));

  int get steps => events.whereType<VideoEditEvent$Step>().length;

  double xAt(double seconds) => tools.xOf(at(seconds))!;

  /// Drags from [from] to [to] seconds, without letting go.
  void hold(double from, double to, {double grip = 0}) {
    tools
      ..pointerDown(1, xAt(from) + grip)
      ..pointerMove(1, xAt(to) + grip);
  }

  void drag(double from, double to, {double grip = 0}) {
    hold(from, to, grip: grip);
    tools.pointerUp(1);
  }

  static double seconds(Duration time) => time.inMicroseconds / 1000000;

  static Duration at(double seconds) =>
      Duration(microseconds: (seconds * 1000000).round());

  static VideoTrim trim(double start, double end) =>
      VideoTrim(at(start), at(end));
}
