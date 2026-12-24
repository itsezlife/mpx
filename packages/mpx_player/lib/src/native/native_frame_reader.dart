import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show PlatformException;
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/frames/player_frame_reader.dart';
import 'package:mpx_player/src/native/player_messages.g.dart';
import 'package:mpx_player/src/player/player_op.dart';

/// A source ready for the platform, and what withdraws it (null when nothing
/// was published for it).
typedef NativeFrameSource = ({
  NativePlayerSource source,
  Future<void> Function()? withdraw,
});

/// The platform's frame reader: one native reader per video, opened at the
/// first request and asked for one frame at a time.
///
/// The queue is here rather than on the platform: answers keep the order of
/// the requests, a request cancelled while it waits costs the platform
/// nothing, and a cancel names no request (only one runs).
final class NativeFrameReader implements PlayerFrameReader {
  /// Creates the reader over [host]. [open] finds and publishes the source;
  /// [send] runs a command nobody waits for and reports its error;
  /// [onRelease] is told once the reader is released.
  NativeFrameReader({
    required PlayerFrameHostApi host,
    required Future<NativeFrameSource> Function() open,
    required Future<void> Function(Future<void> command) send,
    required void Function(NativeFrameReader reader) onRelease,
  }) : _host = host,
       _openSource = open,
       _send = send,
       _onRelease = onRelease;

  final PlayerFrameHostApi _host;
  final Future<NativeFrameSource> Function() _openSource;
  final Future<void> Function(Future<void> command) _send;
  final void Function(NativeFrameReader reader) _onRelease;

  final Queue<_FrameRequest> _waiting = Queue();
  _FrameRequest? _running;
  // The native reader, once asked for; a failed opening is forgotten, so the
  // next request tries again.
  Future<_OpenReader>? _reader;
  // The native reader a frame is being read from now.
  int? _reading;
  bool _released = false;

  @override
  Future<VideoFrame?> frameAt(
    Duration position, {
    int? maxSide,
    VideoFramePrecision precision = VideoFramePrecision.exact,
    CancellationToken? cancellation,
  }) {
    assert(maxSide == null || maxSide > 0, 'A side is positive.');
    final request = _FrameRequest(
      position.isNegative ? Duration.zero : position,
      maxSide,
      precision,
    );
    if (_released) {
      request.drop();
      return request.answer;
    }
    _waiting.add(request);
    final forget = cancellation?.onCancel(() => _cancel(request));
    if (_running == null) unawaited(_drain());
    return forget == null
        ? request.answer
        : request.answer.whenComplete(forget);
  }

  void _cancel(_FrameRequest request) {
    if (request.isDone) return;
    request.drop();
    final reading = _reading;
    if (identical(request, _running) && reading != null) {
      unawaited(_send(_host.cancelFrame(reading)));
    }
  }

  @override
  void release() {
    if (_released) return;
    _released = true;
    _running?.drop();
    for (final request in _waiting) {
      request.drop();
    }
    _waiting.clear();
    final reader = _reader;
    if (reader != null) unawaited(_close(reader));
    _onRelease(this);
  }

  Future<void> _close(Future<_OpenReader> opening) async {
    final _OpenReader reader;
    try {
      reader = await opening;
    } on Object {
      // Nothing was opened; the request that asked for it was told why.
      return;
    }
    await _send(_host.closeFrames(reader.id));
    if (reader.withdraw case final withdraw?) await _send(withdraw());
  }

  Future<void> _drain() async {
    while (_waiting.isNotEmpty) {
      final request = _waiting.removeFirst();
      if (request.isDone) continue;
      _running = request;
      try {
        await _read(request);
      } on Object catch (error, stackTrace) {
        request.fail(error, stackTrace);
      }
    }
    _running = null;
  }

  Future<void> _read(_FrameRequest request) async {
    final reader = await (_reader ??= _open());
    if (request.isDone) return;
    _reading = reader.id;
    final NativeFrame? frame;
    try {
      frame = await _host.readFrame(
        NativeFrameRequest(
          readerId: reader.id,
          positionUs: request.position.inMicroseconds,
          exact: request.precision == VideoFramePrecision.exact,
          maxSide: request.maxSide,
        ),
      );
    } finally {
      _reading = null;
    }
    if (request.isDone) return;
    if (frame == null) throw StateError('The platform read no frame');
    final time = Duration(microseconds: frame.positionUs);
    // The first frame of a video may start a little after its zero; it still
    // is the one that shows there.
    final isLate =
        request.precision == VideoFramePrecision.exact &&
        time > request.position;
    final image = await _upload(frame);
    request.give(
      VideoFrame(time: isLate ? request.position : time, image: image),
    );
  }

  Future<_OpenReader> _open() async {
    try {
      final (:source, :withdraw) = await _openSource();
      try {
        return (id: await _host.openFrames(source), withdraw: withdraw);
      } on Object {
        if (withdraw != null) unawaited(_send(withdraw()));
        rethrow;
      }
    } on Object {
      _reader = null;
      rethrow;
    }
  }

  static Future<ui.Image> _upload(NativeFrame frame) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      frame.rgba,
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

typedef _OpenReader = ({int id, Future<void> Function()? withdraw});

final class _FrameRequest {
  _FrameRequest(this.position, this.maxSide, this.precision);

  final Duration position;
  final int? maxSide;
  final VideoFramePrecision precision;
  final Completer<VideoFrame?> _completer = Completer();

  Future<VideoFrame?> get answer => _completer.future;

  bool get isDone => _completer.isCompleted;

  /// Ends it without a frame.
  void drop() {
    if (!isDone) _completer.complete();
  }

  /// Answers it, or lets [frame] go when it ended meanwhile.
  void give(VideoFrame frame) =>
      isDone ? frame.dispose() : _completer.complete(frame);

  void fail(Object error, StackTrace stackTrace) {
    if (isDone) return;
    MpxDiagnostics.current.emit(
      MpxEventLevel.warning,
      PlayerOp.frameNotRead,
      fields: () => {
        'milliseconds': position.inMilliseconds,
        'exact': precision == VideoFramePrecision.exact,
      },
      error: error,
      stackTrace: stackTrace,
    );
    // The platform's own words are the cause; every failure to read is one
    // code, since nothing a caller can do depends on which it was.
    _completer.completeError(
      VideoFrameFailed(
        VideoFrameFailed.unreadable,
        cause: error is PlatformException ? error.message : error,
      ),
      stackTrace,
    );
  }
}
