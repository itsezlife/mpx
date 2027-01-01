import 'dart:convert';

import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_word.dart';

/// Reads what the library writes: a live session's events and a file's words,
/// both as JSON arrays. Times are seconds with two decimals.
abstract final class TinyasrJson {
  /// The events of a push or a finish. One of a kind this client does not know
  /// is left out: new kinds have appeared under the same version.
  static List<TinyasrTextEvent> events(String json) => [
    for (final event in _list(json))
      ?switch (event) {
        {'type': 'commit', 'words': final List<Object?> words} =>
          TinyasrCommitted(_words(words)),
        {
          'type': 'partial',
          'open': final List<Object?> open,
          'tail': final List<Object?> tail,
        } =>
          TinyasrProvisional(open: _words(open), tail: _words(tail)),
        {'type': 'replace', 'words': final List<Object?> words} =>
          TinyasrReplaced(_words(words)),
        {'type': 'eou', 'at': final num at, 'p': final num p} =>
          TinyasrPhraseEnd(at: _time(at), probability: p.toDouble()),
        _ => null,
      },
  ];

  /// The words of a piece of a file.
  static List<TinyasrWord> words(String json) => _words(_list(json));

  static List<Object?> _list(String json) => switch (jsonDecode(json)) {
    final List<Object?> list => list,
    _ => throw const FormatException('not a list of events or words'),
  };

  static List<TinyasrWord> _words(List<Object?> words) => [
    for (final word in words)
      switch (word) {
        {
          'text': final String text,
          'start': final num start,
          'end': final num end,
        } =>
          TinyasrWord(
            text,
            start: _time(start),
            end: _time(end),
            isJoined: word['join'] == true,
          ),
        // Without the word: it is what somebody said.
        _ => throw const FormatException('a word without its text or times'),
      },
  ];

  static Duration _time(num seconds) =>
      Duration(milliseconds: (seconds * 1000).round());
}
