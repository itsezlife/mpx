import 'package:mpx_core/mpx_core.dart';
import 'package:tinyasr/tinyasr.dart';

/// The words of a recording as they are found, in the form a host keeps.
final class ClipWords {
  /// Takes [before], the silence the recogniser heard first, off every time.
  ClipWords({this.before = Duration.zero});

  /// The silence before the sound.
  final Duration before;

  final List<SpokenWord> _words = [];

  /// All of them so far.
  SpokenText get text => SpokenText(List.unmodifiable(_words));

  /// Adds what [event] tells. Whether it told any.
  bool add(TinyasrEvent event) {
    switch (event) {
      case TinyasrCommitted(:final words):
        words.forEach(_add);
        return words.isNotEmpty;
      case TinyasrReplaced(:final words):
        _words.clear();
        words.forEach(_add);
        return true;
      case TinyasrProvisional() ||
          TinyasrPhraseEnd() ||
          TinyasrProgress() ||
          TinyasrDone() ||
          TinyasrFailed():
        return false;
    }
  }

  void _add(TinyasrWord word) {
    // After a line break there is no space.
    final isApart =
        _words.isNotEmpty &&
        !word.isJoined &&
        _words.last.text.trimRight() == _words.last.text;
    _words.add(
      SpokenWord(
        isApart ? ' ${word.text}' : word.text,
        start: _timeOf(word.start),
        end: _timeOf(word.end),
      ),
    );
  }

  Duration _timeOf(Duration time) =>
      time < before ? Duration.zero : time - before;
}
