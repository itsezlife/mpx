import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// A piece of [SpokenText]: a word, or as much as the recogniser times at
/// once.
@immutable
final class SpokenWord {
  /// Creates a piece.
  const SpokenWord(this.text, {required this.start, required this.end});

  /// The text as it is written after the piece before, with the space or the
  /// mark that comes between.
  final String text;

  /// Where it begins in the sound.
  final Duration start;

  /// Where it ends.
  final Duration end;

  @override
  bool operator ==(Object other) =>
      other is SpokenWord &&
      other.text == text &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(text, start, end);

  @override
  String toString() => 'SpokenWord($text, $start - $end)';
}

/// What was said in a sound, with where in it.
@immutable
final class SpokenText {
  /// Creates a text of [words], in order.
  const SpokenText([this.words = const []]);

  /// Its pieces.
  final List<SpokenWord> words;

  /// The whole text.
  String get text => words.map((word) => word.text).join().trim();

  /// Whether nothing is written in it.
  bool get isEmpty => text.isEmpty;

  /// The words of the sound [range] keeps, timed from its start; a word cut in
  /// two is kept when its middle is. All of them for null.
  SpokenText within(RecordTrim? range) => range == null
      ? this
      : SpokenText([
          for (final SpokenWord(:text, :start, :end) in words)
            if ((start + end) ~/ 2 case final middle
                when middle >= range.start && middle < range.end)
              SpokenWord(
                text,
                start: start < range.start
                    ? Duration.zero
                    : start - range.start,
                end: (end > range.end ? range.end : end) - range.start,
              ),
        ]);

  /// This text and then [next], whose sound begins at [at]. A space comes
  /// between where neither has one.
  SpokenText followedBy(SpokenText next, {required Duration at}) {
    if (next.words.isEmpty) return this;
    final gap =
        words.isNotEmpty &&
        words.last.text.trimRight() == words.last.text &&
        next.words.first.text.trimLeft() == next.words.first.text;
    return SpokenText([
      ...words,
      for (final (i, word) in next.words.indexed)
        SpokenWord(
          i == 0 && gap ? ' ${word.text}' : word.text,
          start: word.start + at,
          end: word.end + at,
        ),
    ]);
  }

  @override
  bool operator ==(Object other) =>
      other is SpokenText && listEquals(other.words, words);

  @override
  int get hashCode => Object.hashAll(words);

  @override
  String toString() => 'SpokenText($text)';
}
