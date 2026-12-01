import 'dart:math' as math;

import 'package:meta/meta.dart';

/// How long a job held by a transient failure waits before it runs again.
///
/// A transient failure is one that may pass on its own: a timeout, a lost
/// connection, a server error, a rate limit. While the device is online,
/// an upload that gives up on one and a publisher that answers
/// `PublishOutcome.unreachable` are not failed: the job waits
/// [delayAfter] its consecutive transient failures and runs again, with no
/// limit on the number of tries. A rate limit's own wait
/// (`PublishOutcome.unreachable(retryAfter:)`) replaces the delay.
///
/// The delay doubles from [initialDelay] up to [maxDelay] with no jitter:
/// each job waits on its own line, so there is no crowd of clients to
/// spread out, and a test can tell each wait exactly.
@immutable
final class TransientBackoff {
  /// A backoff from [initialDelay], growing by [factor] up to [maxDelay].
  const TransientBackoff({
    this.initialDelay = const Duration(seconds: 1),
    this.factor = 2,
    this.maxDelay = const Duration(seconds: 60),
  }) : assert(factor >= 1, 'factor must be at least 1');

  /// 1 s, doubling, at most 60 s.
  static const TransientBackoff standard = TransientBackoff();

  /// The wait after the first transient failure.
  final Duration initialDelay;

  /// How much each further failure multiplies the wait.
  final double factor;

  /// The longest wait.
  final Duration maxDelay;

  /// The wait after [failures] consecutive transient failures (1 for the
  /// first).
  Duration delayAfter(int failures) {
    final micros =
        initialDelay.inMicroseconds *
        math.pow(factor, math.max(0, failures - 1));
    return Duration(
      microseconds: math.min(micros, maxDelay.inMicroseconds).round(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TransientBackoff &&
      other.initialDelay == initialDelay &&
      other.factor == factor &&
      other.maxDelay == maxDelay;

  @override
  int get hashCode => Object.hash(initialDelay, factor, maxDelay);

  @override
  String toString() =>
      'TransientBackoff($initialDelay x$factor, max $maxDelay)';
}
