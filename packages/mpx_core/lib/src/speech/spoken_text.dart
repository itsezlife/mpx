import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// Where a word is written in [SpokenText.text]: the characters from [start]
/// up to [end], without the space or the mark before it.
typedef SpokenWordRange = ({int start, int end});

/// A piece of [SpokenText]: a word, or as much as the recogniser times at
/// once.
@immutable
final class SpokenWord {
  /// Creates a piece.
  const SpokenWord(
    this.text, {
    required this.start,
    required this.end,
    this.isProvisional = false,
  });

  /// The text as it is written after the piece before, with the space or the
  /// mark that comes between.
  final String text;

  /// Where it begins in the sound.
  final Duration start;

  /// Where it ends.
  final Duration end;

  /// Whether the recogniser may still change it or take it back. One that is
  /// not provisional is committed.
  final bool isProvisional;

  @override
  bool operator ==(Object other) =>
      other is SpokenWord &&
      other.text == text &&
      other.start == start &&
      other.end == end &&
      other.isProvisional == isProvisional;

  @override
  int get hashCode => Object.hash(text, start, end, isProvisional);

  // What was said is the user's: it goes into no log.
  @override
  String toString() =>
      'SpokenWord($start - $end${isProvisional ? ', provisional' : ''})';
}

/// What was said in a sound, with where in it.
@immutable
final class SpokenText {
  /// Creates a text of [words], in order.
  const SpokenText([this.words = const []]) : isTimed = true;

  const SpokenText._(this.words, {required this.isTimed});

  /// A text whose recogniser told no times: one piece, at the start of the
  /// sound.
  SpokenText.untimed(String text)
    : words = text.isEmpty
          ? const []
          : [SpokenWord(text, start: Duration.zero, end: Duration.zero)],
      isTimed = false;

  /// Its pieces.
  final List<SpokenWord> words;

  /// Whether the times of [words] mean anything. Without them no word can be
  /// followed in playback, and a trim takes none away.
  final bool isTimed;

  /// The whole text.
  String get text => words.map((word) => word.text).join().trim();

  /// Whether nothing is written in it.
  bool get isEmpty => text.isEmpty;

  /// Whether the recogniser may still change a word of it.
  bool get isProvisional => words.any((word) => word.isProvisional);

  /// This text with every word committed as it stands.
  SpokenText get committed => isProvisional
      ? SpokenText._([
          for (final SpokenWord(:text, :start, :end) in words)
            SpokenWord(text, start: start, end: end),
        ], isTimed: isTimed)
      : this;

  /// Where each of [words] is in [text], for a reader that marks a word by its
  /// characters. A piece without letters has an empty range.
  List<SpokenWordRange> get ranges {
    final whole = words.map((word) => word.text).join();
    final skipped = whole.length - whole.trimLeft().length;
    final length = whole.trim().length;
    var at = -skipped;
    return [
      for (final SpokenWord(:text) in words)
        () {
          final from = at + text.length - text.trimLeft().length;
          final to = at + text.trimRight().length;
          at += text.length;
          final start = from.clamp(0, length);
          return (start: start, end: to.clamp(start, length));
        }(),
    ];
  }

  /// The words of the sound [range] keeps, timed from its start; a word cut in
  /// two is kept when its middle is. All of them for null, and for a text that
  /// is not timed.
  SpokenText within(RecordTrim? range) => range == null || !isTimed
      ? this
      : SpokenText([
          for (final SpokenWord(:text, :start, :end, :isProvisional) in words)
            if ((start + end) ~/ 2 case final middle
                when middle >= range.start && middle < range.end)
              SpokenWord(
                text,
                start: start < range.start
                    ? Duration.zero
                    : start - range.start,
                end: (end > range.end ? range.end : end) - range.start,
                isProvisional: isProvisional,
              ),
        ]);

  /// This text and then [next], whose sound begins at [at]. A space comes
  /// between where neither has one. Timed only when both are.
  SpokenText followedBy(SpokenText next, {required Duration at}) {
    if (next.words.isEmpty) return this;
    final gap =
        words.isNotEmpty &&
        words.last.text.trimRight() == words.last.text &&
        next.words.first.text.trimLeft() == next.words.first.text;
    return SpokenText._([
      ...words,
      for (final (i, word) in next.words.indexed)
        SpokenWord(
          i == 0 && gap ? ' ${word.text}' : word.text,
          start: word.start + at,
          end: word.end + at,
          isProvisional: word.isProvisional,
        ),
    ], isTimed: isTimed && next.isTimed);
  }

  @override
  bool operator ==(Object other) =>
      other is SpokenText &&
      other.isTimed == isTimed &&
      listEquals(other.words, words);

  @override
  int get hashCode => Object.hash(isTimed, Object.hashAll(words));

  @override
  String toString() => 'SpokenText(${words.length} words)';
}
