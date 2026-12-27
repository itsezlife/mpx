import 'dart:math' as math;

/// How a platform player reports while it plays, told once a second for the
/// diagnostics: whether its position moves with every report, and how far the
/// playhead shown was from it.
final class ReportPace {
  int? _since;
  int? _lastAt;
  Duration? _last;
  int _reports = 0;
  int _repeats = 0;
  Duration _step = Duration.zero;
  int _gapUs = 0;
  Duration _off = Duration.zero;

  /// A report of [position], read at [at] in microseconds, while the playhead
  /// was [shown]. [tell] gets a line for every second of them.
  void took(
    Duration position, {
    required int at,
    required Duration shown,
    required void Function(String line) tell,
  }) {
    final (last, lastAt) = (_last, _lastAt);
    _last = position;
    _lastAt = at;
    // A pause lies between, or this is the first.
    if (last == null || lastAt == null || at - lastAt > 1000000) {
      return _begin(at);
    }
    _reports++;
    if (position == last) _repeats++;
    _step = _longer(_step, (position - last).abs());
    _gapUs = math.max(_gapUs, at - lastAt);
    _off = _longer(_off, (shown - position).abs());
    if (at - _since! < 1000000) return;
    tell(
      'pace: $_reports reports, $_repeats repeat the position, '
      'the longest step ${_step.inMilliseconds} ms, '
      'the longest gap ${_gapUs ~/ 1000} ms, '
      'the playhead off by ${_off.inMilliseconds} ms at most',
    );
    _begin(at);
  }

  void _begin(int at) {
    _since = at;
    _reports = _repeats = _gapUs = 0;
    _step = _off = Duration.zero;
  }

  static Duration _longer(Duration a, Duration b) => a > b ? a : b;
}
