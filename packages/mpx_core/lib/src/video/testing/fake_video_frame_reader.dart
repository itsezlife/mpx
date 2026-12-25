import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/pipeline/cancellation_token.dart';
import 'package:mpx_core/src/video/video_frame_reader.dart';

/// One request a [FakeVideoFrameReader] was given.
final class FakeVideoFrameRequest {
  FakeVideoFrameRequest._(this.position, this.maxSide, this.precision);

  /// The asked time.
  final Duration position;

  /// The longest side asked for.
  final int? maxSide;

  /// How near the frame had to be.
  final VideoFramePrecision precision;

  final Completer<VideoFrame?> _answer = Completer();

  /// Whether it was answered, cancelled or failed.
  bool get isDone => _answer.isCompleted;
}

/// A [VideoFrameReader] over a video that is not there: every frame is one
/// flat colour, [colorAt] of its time.
///
/// It answers by itself a microtask later; with [hold] it waits for
/// [answerHeld].
final class FakeVideoFrameReader implements VideoFrameReader {
  /// Creates the reader of a video of [size] and [duration].
  FakeVideoFrameReader({
    this.size = const MediaDimensions(1280, 720),
    this.duration = const Duration(seconds: 60),
    this.frameDuration = const Duration(milliseconds: 40),
    this.keyframeEvery = const Duration(seconds: 1),
  });

  /// The size of a full frame.
  final MediaDimensions size;

  /// How long the video is.
  final Duration duration;

  /// How long one frame shows.
  final Duration frameDuration;

  /// How far apart the frames are that a nearby request finds.
  final Duration keyframeEvery;

  /// Every request, oldest first.
  final List<FakeVideoFrameRequest> requests = [];

  /// Fails the next answers with this, while it is set.
  VideoFrameFailed? failure;

  /// Whether answers wait for [answerHeld].
  bool hold = false;

  bool _released = false;

  /// The time of the frame that shows at [position].
  Duration timeAt(Duration position) => _exact(position);

  /// The colour of the frame that shows at [position].
  ui.Color colorAt(Duration position) => ui.Color(
    0xFF000000 |
        _exact(position).inMicroseconds ~/ frameDuration.inMicroseconds,
  );

  @override
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  }) {
    final request = FakeVideoFrameRequest._(position, maxSide, precision);
    requests.add(request);
    if (_released) {
      request._answer.complete();
      return request._answer.future;
    }
    cancellation?.onCancel(() => _drop(request));
    if (!hold) scheduleMicrotask(() => _give(request));
    return request._answer.future;
  }

  /// Answers every request held so far, in order.
  void answerHeld() => requests.forEach(_give);

  /// Releases the reader, as whoever made it would: what is waiting ends
  /// without a frame.
  void release() {
    _released = true;
    requests.forEach(_drop);
  }

  void _drop(FakeVideoFrameRequest request) {
    if (!request.isDone) request._answer.complete();
  }

  void _give(FakeVideoFrameRequest request) {
    if (request.isDone) return;
    if (failure case final failure?) {
      request._answer.completeError(failure);
      return;
    }
    final time = switch (request.precision) {
      VideoFramePrecision.exact => _exact(request.position),
      VideoFramePrecision.nearby => _floor(
        _exact(request.position),
        keyframeEvery,
      ),
    };
    request._answer.complete(
      VideoFrame(time: time, image: _draw(time, request.maxSide)),
    );
  }

  Duration _exact(Duration position) {
    final last = _floor(
      duration - const Duration(microseconds: 1),
      frameDuration,
    );
    if (position.isNegative) return Duration.zero;
    final time = _floor(position, frameDuration);
    return time > last ? last : time;
  }

  static Duration _floor(Duration time, Duration step) =>
      step * (time.inMicroseconds ~/ step.inMicroseconds);

  ui.Image _draw(Duration time, int? maxSide) {
    final longSide = math.max(size.width, size.height);
    final scale = maxSide == null ? 1.0 : math.min(1, maxSide / longSide);
    final width = math.max(1, (size.width * scale).round());
    final height = math.max(1, (size.height * scale).round());
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(colorAt(time), ui.BlendMode.src);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }
}
