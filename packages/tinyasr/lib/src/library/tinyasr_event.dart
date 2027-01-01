import 'package:meta/meta.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_word.dart';

/// What a recognition tells, in order.
///
/// The text of a run is the words of every [TinyasrCommitted], then those of
/// the last [TinyasrProvisional]; a [TinyasrReplaced] takes the place of both.
@immutable
sealed class TinyasrEvent {
  const TinyasrEvent();
}

/// What the library itself tells about the text.
sealed class TinyasrTextEvent extends TinyasrEvent {
  const TinyasrTextEvent();
}

/// Words that are final, after all before them.
final class TinyasrCommitted extends TinyasrTextEvent {
  /// Creates the event.
  const TinyasrCommitted(this.words);

  /// The new words.
  final List<TinyasrWord> words;

  @override
  bool operator ==(Object other) =>
      other is TinyasrCommitted && TinyasrWord.same(other.words, words);

  @override
  int get hashCode => Object.hashAll(words);

  @override
  String toString() => 'TinyasrCommitted($words)';
}

/// Words that may still change, in place of the last such event's. Both lists
/// empty take them away.
final class TinyasrProvisional extends TinyasrTextEvent {
  /// Creates the event.
  const TinyasrProvisional({required this.open, required this.tail});

  /// The unfinished sentence, heard with what is around it: the surer part.
  final List<TinyasrWord> open;

  /// The newest words after [open], heard only once.
  final List<TinyasrWord> tail;

  @override
  bool operator ==(Object other) =>
      other is TinyasrProvisional &&
      TinyasrWord.same(other.open, open) &&
      TinyasrWord.same(other.tail, tail);

  @override
  int get hashCode => Object.hash(Object.hashAll(open), Object.hashAll(tail));

  @override
  String toString() => 'TinyasrProvisional(open: $open, tail: $tail)';
}

/// The whole text again, in place of every word committed so far. Comes once,
/// at the end of live sound and only with a paragraph model.
final class TinyasrReplaced extends TinyasrTextEvent {
  /// Creates the event.
  const TinyasrReplaced(this.words);

  /// All the words.
  final List<TinyasrWord> words;

  @override
  bool operator ==(Object other) =>
      other is TinyasrReplaced && TinyasrWord.same(other.words, words);

  @override
  int get hashCode => Object.hashAll(words);

  @override
  String toString() => 'TinyasrReplaced($words)';
}

/// A pause in live sound, and whether the speaker has finished.
final class TinyasrPhraseEnd extends TinyasrTextEvent {
  /// Creates the event.
  const TinyasrPhraseEnd({required this.at, required this.probability});

  /// The time of the pause.
  final Duration at;

  /// How likely the speaker has finished, 0 to 1.
  final double probability;

  /// Whether the library takes the phrase for finished.
  bool get isFinished => probability > 0.5;

  @override
  bool operator ==(Object other) =>
      other is TinyasrPhraseEnd &&
      other.at == at &&
      other.probability == probability;

  @override
  int get hashCode => Object.hash(at, probability);

  @override
  String toString() => 'TinyasrPhraseEnd($at, $probability)';
}

/// How much sound a run has worked through. Only a recogniser tells it.
final class TinyasrProgress extends TinyasrEvent {
  /// Creates the event.
  const TinyasrProgress(this.position);

  /// The end of what was heard, from the start of the sound. Live, it is what
  /// was added; what a caller added beyond it is still waiting.
  final Duration position;

  @override
  bool operator ==(Object other) =>
      other is TinyasrProgress && other.position == position;

  @override
  int get hashCode => position.hashCode;

  @override
  String toString() => 'TinyasrProgress($position)';
}

/// The run is over and its text complete. The last event of a run.
final class TinyasrDone extends TinyasrEvent {
  /// Creates the event.
  const TinyasrDone();

  @override
  String toString() => 'TinyasrDone()';
}

/// The run failed; the words before it stay true. The last event of a run.
final class TinyasrFailed extends TinyasrEvent {
  /// Creates the event.
  const TinyasrFailed(this.reason);

  /// Why.
  final TinyasrException reason;

  @override
  String toString() => 'TinyasrFailed($reason)';
}
