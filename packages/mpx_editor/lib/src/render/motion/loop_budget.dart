import 'dart:math' as math;

/// Shares a limit of bytes out among the loops of one edit, whose sizes are
/// only known once they are packed.
///
/// Each is allowed an equal part of what is left. One that goes over it waits
/// until the others are written: what those leave is then shared again, and
/// only if that is still too little is it made smaller. So one loop of real
/// footage does not take detail from light ones beside it, and is reduced only
/// as far as it must be.
///
/// The one place this is decided. How large the limit is says
/// `MotionPolicy.maxBytes`.
final class LoopBudget<T> {
  /// Begins with [loops], each with the longest side it would have.
  LoopBudget(this.maxBytes, Map<T, int> loops)
    : _waiting = [
        for (final MapEntry(:key, :value) in loops.entries)
          _Waiting(key, value),
      ];

  /// The most bytes of all together.
  final int maxBytes;

  /// The least of a side worth sending; what is over the limit even so cannot
  /// be written.
  static const int leastSide = 64;

  final List<_Waiting<T>> _waiting;
  int _used = 0;

  /// What to write next, or null when all is written. A side of 0 is one for
  /// which there is no room at any size worth sending.
  LoopTurn<T>? get next {
    if (_waiting.isEmpty) return null;
    final loop = _waiting.first;
    final allowed = math.max(0, maxBytes - _used) ~/ _waiting.length;
    var side = loop.side;
    if (loop.estimate case final estimate? when estimate > allowed) {
      // Bytes go with the area, and a little is kept back: small frames pack
      // less well.
      side = (side * math.sqrt(allowed / estimate) * 0.95).floor();
      if (side < math.min(leastSide, loop.wanted)) side = 0;
    }
    return LoopTurn._(loop.loop, side, allowed);
  }

  /// The loop of [turn] is written and took [bytes].
  void written(LoopTurn<T> turn, int bytes) {
    _waiting.removeAt(0);
    _used += bytes;
  }

  /// The loop of [turn] would take about [estimate] bytes at its side, more
  /// than it may.
  void tooLarge(LoopTurn<T> turn, int estimate) => _waiting
    ..add(
      _waiting.removeAt(0)
        ..side = turn.side
        ..estimate = math.max(estimate, turn.allowed + 1),
    );
}

/// What a [LoopBudget] says to do next.
final class LoopTurn<T> {
  const LoopTurn._(this.loop, this.side, this.allowed);

  /// The loop.
  final T loop;

  /// The longest side of its frames.
  final int side;

  /// The bytes its file may have.
  final int allowed;
}

final class _Waiting<T> {
  _Waiting(this.loop, this.side) : wanted = side;

  final T loop;
  final int wanted;
  int side;
  int? estimate;
}
