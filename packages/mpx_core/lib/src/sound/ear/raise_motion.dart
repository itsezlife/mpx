import 'package:mpx_core/src/sound/ear/ear_sensors.dart';
import 'package:mpx_core/src/sound/ear/raise_policy.dart';

/// Whether the phone was raised, from its readings: a pure state machine over
/// [EarSample]s, with no clock of its own.
///
/// A raise is a push along gravity one way and then the other,
/// [RaiseMotionRule.count] readings each; or the phone held as at the ear.
final class RaiseMotion {
  /// Creates one that has read nothing.
  RaiseMotion(this.rule);

  /// When a motion counts.
  final RaiseMotionRule rule;

  /// Gravity, and the same following the readings faster.
  _Vector _gravity = (0, 0, 0);
  _Vector _tilt = (0, 0, 0);
  _Vector _movement = (0, 0, 0);
  Duration? _accelerationAt;

  double _pushBefore = 0;

  /// The readings that count so far: one way, and then back. The way is the
  /// sign of the push, 0 before there is one.
  int _out = 0;
  int _way = 0;
  int _back = 0;
  int _weak = 0;
  Duration? _madeAt;

  bool _isUpright = false;
  Duration? _raisedAt;

  bool get _isMade => _back == rule.count;

  /// Takes in [sample]. While [isNear] no new raise begins.
  void read(EarSample sample, {required bool isNear}) {
    switch (sample) {
      case EarSample$Distance():
        _note(sample.at);
        return;
      case EarSample$Gravity(:final x, :final y, :final z):
        _tilt = _gravity = (x, y, z);
      case EarSample$Movement(:final x, :final y, :final z):
        _movement = (x, y, z);
      case EarSample$Acceleration(:final at, :final x, :final y, :final z):
        _split(at, (x, y, z));
    }
    _push(
      _gravity.$1 * _movement.$1 +
          _gravity.$2 * _movement.$2 +
          _gravity.$3 * _movement.$3,
      sample.at,
      isNear: isNear,
    );
    _isUpright =
        rule.countsUpright &&
        _tilt.$2 > rule.uprightAbove &&
        _tilt.$3.abs() < rule.facingBelow &&
        _tilt.$1.abs() > rule.tiltedAbove;
    _note(sample.at);
  }

  /// Tells gravity, which changes slowly, from the movement.
  void _split(Duration at, _Vector read) {
    final before = _accelerationAt;
    _accelerationAt = at;
    final kept = before == null
        ? 0.98
        : 1 /
              (1 +
                  (at - before).inMicroseconds /
                      Duration.microsecondsPerSecond);
    const keptOfTilt = 0.8;
    _gravity = _mix(_gravity, read, kept);
    _tilt = _mix(_gravity, read, keptOfTilt);
    _movement = (
      read.$1 - _gravity.$1,
      read.$2 - _gravity.$2,
      read.$3 - _gravity.$3,
    );
  }

  static _Vector _mix(_Vector a, _Vector b, double ofA) => (
    ofA * a.$1 + (1 - ofA) * b.$1,
    ofA * a.$2 + (1 - ofA) * b.$2,
    ofA * a.$3 + (1 - ofA) * b.$3,
  );

  void _push(double push, Duration at, {required bool isNear}) {
    final before = _pushBefore;
    _pushBefore = push;
    if (_isMade) return;
    // One reading is not believed until the next points the same way.
    if (push == 0 || push.sign != before.sign) return;
    final way = push.sign.toInt();
    final counts = push.abs() > rule.strength;
    if (_way != 0 && _way != way) {
      if (_out == rule.count && counts) {
        _back++;
        if (_isMade) {
          _out = 0;
          _way = 0;
          _weak = 0;
          _madeAt = at;
        }
      } else {
        if (!counts) _weak++;
        if (_weak == rule.weakAllowed || _out != rule.count || _back != 0) {
          _startOver();
        }
      }
    } else if (counts && _back == 0) {
      if (_out < rule.count && !isNear) {
        _way = way;
        _out++;
        if (_out == rule.count) _weak = 0;
      }
    } else {
      if (!counts) _weak++;
      if (_way != way ||
          _weak == rule.weakAllowed ||
          _out != rule.count ||
          _back != 0) {
        _startOver();
      }
    }
  }

  void _startOver() {
    _out = 0;
    _way = 0;
    _back = 0;
    _weak = 0;
  }

  void _note(Duration at) {
    if (_isMade || _isUpright) _raisedAt = at;
  }

  /// Whether the phone counts as raised at [now].
  bool isRaised(Duration now) {
    if (_isMade || _isUpright) return true;
    final last = _raisedAt;
    return last != null && now - last < rule.holdsFor;
  }

  /// Ends a raise that waited too long by [now].
  void expire(Duration now) {
    final madeAt = _madeAt;
    if (madeAt == null || !_isMade || now - madeAt <= rule.lasts) return;
    _startOver();
    _madeAt = null;
  }

  /// The raise was used: the next one is made from the start.
  void use() => _startOver();
}

typedef _Vector = (double x, double y, double z);
