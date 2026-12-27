import 'dart:math' as math;

import 'simulated_host.dart';

/// How a platform player's playhead really goes and is told, over a
/// [SimulatedPlayer]: what a test needs to see whether the one shown keeps its
/// course.
///
/// - Told to play, it says it does at once and stands until its output has
///   sound to give ([standsFor]).
/// - The position it reads is of the last turn of its playback loop, every
///   10 ms, moved on by the time since in whole milliseconds: while the output
///   stands, it reads up to 10 ms ahead and falls back.
/// - A while after the start ([settlesAfter]) it learns how late the output
///   really is and makes up [latencyMs] at a tenth of the speed.
/// - A loop that sleeps until its output wants more ([turnsEvery] a quarter of
///   a second) reads one and the same position from one turn to the next
///   ([goesOnBetween] false).
/// - Reports come every 100 ms, a little late, some of them twice within a
///   millisecond, and take their time on the way to Dart.
final class HardwarePlayer {
  HardwarePlayer(
    this.host,
    this.player, {
    required int seed,
    this.standsFor = const Duration(milliseconds: 180),
    this.settlesAfter = const Duration(milliseconds: 900),
    this.latencyMs = 80,
    this.tellsTwice = true,
    this.standsToSettle = false,
    this.tellsStart = false,
    this.turnsEvery = const Duration(milliseconds: 10),
    this.goesOnBetween = true,
  }) : _random = math.Random(seed) {
    host.now = () => _readAtUs;
  }

  final SimulatedHost host;
  final SimulatedPlayer player;
  final Duration standsFor;
  final Duration settlesAfter;
  final int latencyMs;

  /// Whether some reports come twice: something else changed too.
  final bool tellsTwice;

  /// Whether it stands until the latency is made up, instead of slowing.
  final bool standsToSettle;

  /// Whether it says that it moves only once its sound does.
  final bool tellsStart;

  /// How often its playback loop looks where the output is.
  final Duration turnsEvery;

  /// Whether what it reads goes on between two turns.
  final bool goesOnBetween;
  final math.Random _random;

  int _nowUs = 0;
  int _readAtUs = 0;
  int _startedAtUs = 0;
  int _startUs = 0;
  bool _hasStarted = false;
  double _mediaUs = 0;
  double _turnUs = 0;
  int _turnedAtUs = 0;
  int _nextReportUs = 0;
  final List<(int, bool, int, int)> _onTheWay = [];

  /// Where its sound is.
  Duration get heard => Duration(microseconds: _mediaUs.round());

  /// It was started, or sought, at [us] now.
  void startAt(int us) {
    _startUs = us;
    _hasStarted = false;
    _mediaUs = us.toDouble();
    _turnUs = _mediaUs;
    _turnedAtUs = _nowUs;
    _startedAtUs = _nowUs;
    _nextReportUs = _nowUs;
    _onTheWay.clear();
  }

  double get _rate {
    final since = _nowUs - _startedAtUs - standsFor.inMicroseconds;
    if (since < 0) return 0;
    final settles = since - settlesAfter.inMicroseconds;
    if (settles < 0) return player.speed;
    if (standsToSettle) return settles < latencyMs * 1000 ? 0 : player.speed;
    return player.speed * (settles < latencyMs * 10000 ? 0.9 : 1);
  }

  /// Time goes on by [step]; the reports due arrive.
  void advance(Duration step) {
    for (var left = step.inMicroseconds; left > 0; left -= 1000) {
      final by = math.min(left, 1000);
      _nowUs += by;
      _mediaUs += by * _rate;
      if (_nowUs - _turnedAtUs >= turnsEvery.inMicroseconds) {
        _turnedAtUs = _nowUs;
        _turnUs = _mediaUs;
      }
      if (tellsStart && !_hasStarted && _turnUs - _startUs > 20000) {
        _hasStarted = true;
        _nextReportUs = _nowUs;
      }
      if (_nowUs >= _nextReportUs) {
        _read();
        if (tellsTwice && _random.nextInt(4) == 0) _read();
        _nextReportUs = _nowUs + 100000 + _random.nextInt(8000);
      }
    }
    while (_onTheWay.isNotEmpty && _onTheWay.first.$1 <= _nowUs) {
      final (_, isStarted, position, at) = _onTheWay.removeAt(0);
      _readAtUs = at;
      player
        ..positionUs = position
        ..isPausedAhead = !isStarted
        ..report();
    }
  }

  void _read() {
    final isStarted = !tellsStart || _hasStarted;
    final ahead = goesOnBetween
        ? ((_nowUs - _turnedAtUs) ~/ 1000 * player.speed).floor()
        : 0;
    final last = _onTheWay.isEmpty ? _nowUs : _onTheWay.last.$1;
    _onTheWay.add((
      math.max(last, _nowUs + 500 + _random.nextInt(12000)),
      isStarted,
      isStarted ? (_turnUs ~/ 1000 + ahead) * 1000 : _startUs,
      _nowUs + _random.nextInt(300),
    ));
  }
}
