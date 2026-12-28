import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// How a take may be cut, as one replaceable value.
///
/// A session holds a cut to it ([fit]). A skin asks [shortestIn] how near its
/// two handles may come: part of the answer is a width, which only the skin
/// knows.
@immutable
final class RecordTrimRules {
  /// Creates rules.
  const RecordTrimRules({
    this.offeredFrom = Duration.zero,
    this.shortest = const Duration(seconds: 1),
    this.shortestWidth = 0,
  });

  /// Android.
  static const RecordTrimRules android = RecordTrimRules(shortestWidth: 40);

  /// iOS: a take under two seconds has no handles.
  static const RecordTrimRules ios = RecordTrimRules(
    offeredFrom: Duration(seconds: 2),
    shortestWidth: 56,
  );

  /// The desktop: down to the control in the middle.
  static const RecordTrimRules desktop = RecordTrimRules(
    shortest: Duration(milliseconds: 200),
  );

  /// How long a take has to be to be cut.
  final Duration offeredFrom;

  /// The shortest part that is kept.
  final Duration shortest;

  /// The least there is between two handles, in logical pixels.
  final double shortestWidth;

  /// Whether a take as long as [take] can be cut.
  bool offersFor(Duration take) => take >= offeredFrom;

  /// The shortest part of a take as long as [take] that a skin lets its handles
  /// reach. It draws the whole take [width] wide, and what stands between the
  /// handles needs [centre]. Never longer than [take].
  Duration shortestIn(
    Duration take, {
    required double width,
    double centre = 0,
  }) {
    if (width <= 0) return _least(shortest, take);
    final room = centre > shortestWidth ? centre : shortestWidth;
    final wide = take * (room / width);
    return _least(wide > shortest ? wide : shortest, take);
  }

  /// [range] as it is taken for a take as long as [take]: inside of it and no
  /// shorter than [shortest]. Null keeps all of it. With [keepsEnd] a range
  /// that is too short grows to the front, else to the back.
  RecordTrim? fit(RecordTrim range, Duration take, {bool keepsEnd = false}) {
    if (take <= shortest) return null;
    Duration within(Duration time) =>
        time.isNegative ? Duration.zero : _least(time, take);
    var start = within(range.start);
    var end = within(range.end);
    if (end - start < shortest) {
      if (keepsEnd) {
        start = within(end - shortest);
        end = start + shortest > end ? start + shortest : end;
      } else {
        end = within(start + shortest);
        start = end - shortest < start ? end - shortest : start;
      }
    }
    return start == Duration.zero && end == take
        ? null
        : RecordTrim(start, end);
  }

  static Duration _least(Duration a, Duration b) => a < b ? a : b;

  /// A copy with the given values replaced.
  RecordTrimRules copyWith({
    Duration? offeredFrom,
    Duration? shortest,
    double? shortestWidth,
  }) => RecordTrimRules(
    offeredFrom: offeredFrom ?? this.offeredFrom,
    shortest: shortest ?? this.shortest,
    shortestWidth: shortestWidth ?? this.shortestWidth,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordTrimRules &&
      other.offeredFrom == offeredFrom &&
      other.shortest == shortest &&
      other.shortestWidth == shortestWidth;

  @override
  int get hashCode => Object.hash(offeredFrom, shortest, shortestWidth);
}
