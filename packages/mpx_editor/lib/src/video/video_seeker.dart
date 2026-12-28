import 'dart:async';

import 'package:mpx_core/mpx_core.dart';

/// Starts a timer: `Timer.new`, or a test's.
typedef VideoTimerStart =
    Timer Function(Duration delay, void Function() callback);

/// Seeks a surface to where a finger is, no more often than it can follow:
/// the first wish at once, then the latest one after each [interval].
final class VideoSeeker {
  /// Creates the seeker.
  VideoSeeker(this._surface, this.interval, this._startTimer);

  final VideoSurface _surface;

  /// The least time between two seeks; zero for all of them.
  final Duration interval;

  final VideoTimerStart _startTimer;

  Timer? _pause;
  Duration? _wish;

  /// Shows the frame at [time], now or when the interval is over.
  void seek(Duration time) {
    if (_pause != null) {
      _wish = time;
      return;
    }
    _surface.seekTo(time);
    if (interval > Duration.zero) _pause = _startTimer(interval, _next);
  }

  void _next() {
    _pause = null;
    if (_wish case final wish?) {
      _wish = null;
      seek(wish);
    }
  }

  /// Makes a seek that still waits, now: the finger is gone.
  void flush() {
    final wish = _wish;
    stop();
    if (wish != null) _surface.seekTo(wish);
  }

  /// Drops a seek that still waits.
  void stop() {
    _pause?.cancel();
    _pause = null;
    _wish = null;
  }
}
