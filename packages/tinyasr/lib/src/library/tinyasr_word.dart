import 'package:meta/meta.dart';

/// A word that was heard, with its punctuation and its time.
///
/// With a paragraph model a line or a paragraph break is a word too: `\n` or
/// `\n\n`, joined, with no length.
@immutable
final class TinyasrWord {
  /// Creates a word.
  const TinyasrWord(
    this.text, {
    required this.start,
    required this.end,
    this.isJoined = false,
  });

  /// The word as it is written.
  final String text;

  /// When it begins, from the start of the sound.
  final Duration start;

  /// When it ends.
  final Duration end;

  /// Whether it is written right after the word before it, with no space:
  /// syllables and characters of some scripts, and breaks.
  final bool isJoined;

  /// The text [words] make.
  static String textOf(Iterable<TinyasrWord> words) {
    final text = StringBuffer();
    for (final word in words) {
      if (text.isNotEmpty && !word.isJoined) text.write(' ');
      text.write(word.text);
    }
    return '$text';
  }

  /// Whether both lists hold equal words.
  @internal
  static bool same(List<TinyasrWord> one, List<TinyasrWord> other) {
    if (one.length != other.length) return false;
    for (var i = 0; i < one.length; i++) {
      if (one[i] != other[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is TinyasrWord &&
      other.text == text &&
      other.start == start &&
      other.end == end &&
      other.isJoined == isJoined;

  @override
  int get hashCode => Object.hash(text, start, end, isJoined);

  @override
  String toString() => '$text[$start-$end${isJoined ? ', joined' : ''}]';
}
