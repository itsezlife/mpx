import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/video/video_track.dart';

/// The frames under a timeline as far as they are read, evenly over
/// [window].
///
/// The pictures belong to whoever gave the strip and go when it gives another
/// one: read the strip when painting and keep no picture of it.
@immutable
final class VideoStrip {
  /// Creates the strip.
  const VideoStrip({required this.window, required this.frames, this.failure});

  /// The time the frames cover.
  final VideoTrim window;

  /// One picture per cell, to be drawn covering it; null until it is read.
  final List<ui.Image?> frames;

  /// Why the rest of the frames will not come, or null.
  final VideoFrameFailed? failure;
}

/// Reads the frames of one strip, one after the other, and owns them.
final class VideoStripReader {
  /// Creates the reader over [_reader]; [_onChanged] is called with every
  /// new [strip].
  VideoStripReader(this._reader, this._onChanged);

  final VideoFrameReader _reader;
  final VoidCallback _onChanged;

  VideoTrim? _window;
  int _side = 0;
  List<ui.Image?> _frames = const [];
  // How many of the frames are read; the others are none or stand-ins.
  int _readCount = 0;
  CancellationToken? _token;

  /// The strip now; null before the first [show].
  VideoStrip? get strip => _strip;
  VideoStrip? _strip;

  /// The most bytes of pictures kept while nothing shows them. The strips of
  /// the editor's own looks have less than one megabyte.
  static const int _mostKept = 8 << 20;

  /// Reads the frames of [track] it does not have yet. [standIns] are shown
  /// until they come; they stay their owner's.
  void show(VideoTrack track, {VideoStrip? standIns}) {
    final count = track.frameCount;
    if (_window == track.window &&
        _frames.length == count &&
        _side == track.frameSide) {
      if (_token == null) _start(track);
      return;
    }
    final old = _frames;
    _token?.cancel();
    _window = track.window;
    _side = track.frameSide;
    _frames = [
      for (var i = 0; i < count; i++)
        _pictureAt(standIns, _timeOf(track.window, i, count))?.clone(),
    ];
    _readCount = 0;
    _publish();
    _dispose(old);
    _start(track);
  }

  /// Nothing shows the frames for a while: stops reading, and keeps what it has
  /// for the next [show], unless that is too much.
  void rest() {
    _token?.cancel();
    _token = null;
    final kept = _frames.nonNulls.fold(
      0,
      (bytes, frame) => bytes + frame.width * frame.height * 4,
    );
    if (kept > _mostKept) clear();
  }

  /// Drops the frames.
  void clear() {
    if (_window == null) return;
    _token?.cancel();
    _token = null;
    _window = null;
    _strip = null;
    _onChanged();
    _dispose(_frames);
    _frames = const [];
  }

  /// Releases the frames without a call back.
  void dispose() {
    _token?.cancel();
    _dispose(_frames);
    _frames = const [];
  }

  void _start(VideoTrack track) =>
      unawaited(_read(track, _token = CancellationToken()));

  Future<void> _read(VideoTrack track, CancellationToken token) async {
    final count = _frames.length;
    final cell = track.window.duration ~/ count;
    for (var i = _readCount; i < count; i++) {
      final VideoFrame? frame;
      try {
        frame = await _reader.frameAt(
          _timeOf(track.window, i, count),
          maxSide: track.frameSide,
          // A sync frame may be a second away: near enough between cells
          // further apart than that, the same picture over and over in a
          // zoomed strip.
          precision: cell < const Duration(seconds: 1)
              ? VideoFramePrecision.exact
              : VideoFramePrecision.nearby,
          cancellation: token,
        );
      } on VideoFrameFailed catch (failure) {
        if (!token.isCancelled) _publish(failure);
        return;
      }
      if (token.isCancelled || frame == null) {
        frame?.dispose();
        return;
      }
      final old = _frames[i];
      _frames[i] = frame.image;
      _readCount = i + 1;
      _publish();
      old?.dispose();
    }
  }

  void _publish([VideoFrameFailed? failure]) {
    _strip = VideoStrip(
      window: _window!,
      frames: List.unmodifiable(_frames),
      failure: failure,
    );
    _onChanged();
  }

  static Duration _timeOf(VideoTrim window, int cell, int count) =>
      window.start + window.duration * cell ~/ count;

  static ui.Image? _pictureAt(VideoStrip? strip, Duration time) {
    if (strip == null) return null;
    final cell =
        (time - strip.window.start).inMicroseconds *
        strip.frames.length ~/
        strip.window.duration.inMicroseconds;
    return strip.frames[cell.clamp(0, strip.frames.length - 1)];
  }

  static void _dispose(List<ui.Image?> frames) {
    for (final frame in frames) {
      frame?.dispose();
    }
  }
}
