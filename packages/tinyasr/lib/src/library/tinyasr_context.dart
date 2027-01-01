import 'package:meta/meta.dart';

/// Text about what is said, which makes its rare words likelier to be heard:
/// names first of all. It counts only with a beam wider than 1.
///
/// The library takes its words from it, at most 32 phrases, and sets no limit
/// to its length, which costs time: cut a text that comes from other people.
@immutable
final class TinyasrContext {
  /// Creates the context; the parts weigh in this order.
  const TinyasrContext({
    this.title,
    this.caption,
    this.description,
    this.score,
  });

  /// The name of the conversation or the speaker.
  final String? title;

  /// A caption of the recording.
  final String? caption;

  /// A description of the conversation.
  final String? description;

  /// How much a word gains, above 0; the library's own value when null.
  final double? score;

  @override
  bool operator ==(Object other) =>
      other is TinyasrContext &&
      other.title == title &&
      other.caption == caption &&
      other.description == description &&
      other.score == score;

  @override
  int get hashCode => Object.hash(title, caption, description, score);

  // Without the texts: they are someone's words.
  @override
  String toString() => 'TinyasrContext(score: $score)';
}
