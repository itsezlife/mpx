import 'dart:math' as math;

/// Finds the best quality whose file is within a limit of bytes, in a few
/// attempts.
///
/// Qualities are the encoder's quantizers, the smallest the best and [worst]
/// the worst.
/// The logarithm of the size falls nearly evenly along them, so each attempt
/// says where the limit lies for the next one: first by a slope that fits most
/// pictures, then by the picture's own.
///
/// Ask for [next], encode at it and say what came of it with [tried], until
/// there is none; [best] is the answer.
final class QualitySearch {
  /// Begins a search under [limit] bytes; without one there is one attempt.
  QualitySearch(this.limit);

  /// The most bytes, or null.
  final int? limit;

  /// The worst quality.
  static const int worst = 63;

  /// The best that is tried: nobody sees what a better one adds, and a plain
  /// picture would else grow to the limit for nothing.
  static const int finest = 18;

  /// The most attempts.
  static const int maxAttempts = 4;

  // A file that fills this part of the limit is not worth another attempt.
  static const double _full = 0.88;

  // Where the next attempt aims, a little under the limit.
  static const double _aim = 0.95;

  // Where half of real stickers are near the limit.
  static const int _first = 42;
  static const double _usualSlope = 0.045;

  final List<({int quality, int bytes})> _attempts = [];
  ({int quality, int bytes})? _fits;
  ({int quality, int bytes})? _over;

  /// How many attempts there were.
  int get attempts => _attempts.length;

  /// The best quality that was within the limit; null while none was.
  int? get best => _fits?.quality;

  /// Quality [quality] made a file of [bytes]; an estimate will do for one that
  /// was given up over the limit.
  void tried(int quality, int bytes) {
    final attempt = (quality: quality, bytes: bytes);
    _attempts.add(attempt);
    if (limit == null || bytes <= limit!) {
      if (_fits == null || quality < _fits!.quality) _fits = attempt;
    } else if (_over == null || quality > _over!.quality) {
      _over = attempt;
    }
  }

  /// The quality to try next; null when the search is over, with nothing found
  /// if [best] is null.
  int? get next {
    final limit = this.limit;
    if (limit == null) return _attempts.isEmpty ? finest : null;
    if (_attempts.isEmpty) return _first;
    if (_attempts.length == maxAttempts || _over?.quality == worst) return null;
    if (_fits case final fits?) {
      if (fits.quality <= finest || fits.bytes >= limit * _full) return null;
    } else if (_attempts.length == maxAttempts - 1) {
      // A file of any quality before none at all.
      return worst;
    }
    final lowest = math.max(finest, (_over?.quality ?? -1) + 1);
    final highest = _fits == null ? worst : _fits!.quality - 1;
    if (lowest > highest) return null;
    final from = _attempts.last;
    // Up to the worse one: over the limit an attempt is lost, under it only a
    // little quality.
    final wanted =
        from.quality + math.log(from.bytes / (limit * _aim)) / _slope;
    return wanted.ceil().clamp(lowest, highest);
  }

  double get _slope {
    if (_attempts.length < 2) return _usualSlope;
    final a = _attempts[_attempts.length - 2];
    final b = _attempts.last;
    final slope = math.log(a.bytes / b.bytes) / (b.quality - a.quality);
    // Two attempts beside each other say little.
    return slope.isFinite ? slope.clamp(0.02, 0.12) : _usualSlope;
  }
}
