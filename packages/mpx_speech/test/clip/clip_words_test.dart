import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/clip/clip_words.dart';
import 'package:tinyasr/tinyasr.dart';

TinyasrWord _word(String text, {int at = 0, bool isJoined = false}) =>
    TinyasrWord(
      text,
      start: Duration(milliseconds: at),
      end: Duration(milliseconds: at + 200),
      isJoined: isJoined,
    );

void main() {
  test('words have spaces, and syllables and breaks have none', () {
    final words = ClipWords()
      ..add(TinyasrCommitted([_word('Hello,'), _word('you.')]))
      ..add(TinyasrCommitted([_word('\n\n', isJoined: true), _word('So')]))
      ..add(TinyasrCommitted([_word('日', isJoined: true)]))
      ..add(TinyasrCommitted([_word('本', isJoined: true)]));
    expect(words.text.text, 'Hello, you.\n\nSo日本');
    expect(words.text.words, hasLength(6));
  });

  test('the silence before is not in the times', () {
    final words = ClipWords(before: const Duration(milliseconds: 250))
      ..add(TinyasrCommitted([_word('a', at: 100), _word('b', at: 1250)]));
    expect(words.text.words, const [
      SpokenWord('a', start: Duration.zero, end: Duration(milliseconds: 50)),
      SpokenWord(
        ' b',
        start: Duration(seconds: 1),
        end: Duration(milliseconds: 1200),
      ),
    ]);
  });

  test('a whole text takes the place of the words', () {
    final words = ClipWords()..add(TinyasrCommitted([_word('no')]));
    expect(words.add(TinyasrReplaced([_word('yes')])), isTrue);
    expect(words.text.text, 'yes');
    expect(words.add(const TinyasrCommitted([])), isFalse);
    expect(words.add(const TinyasrProgress(Duration.zero)), isFalse);
  });
}
