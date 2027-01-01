import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/mpx_speech.dart';

void main() {
  const rules = SpeechLanguageRules();

  // Milliseconds of speech | the bar while speech goes on | at its end.
  for (final (ms, going, ended) in [
    (0, null, null),
    (499, null, null),
    (500, null, 0.60),
    (999, null, 0.60),
    (1000, 0.85, 0.60),
    (1999, 0.85, 0.60),
    (2000, 0.75, 0.60),
    (4999, 0.75, 0.60),
    (5000, 0.60, 0.60),
    (9999, 0.60, 0.60),
    (10000, 0.50, 0.50),
    (60000, 0.50, 0.50),
  ]) {
    test('after $ms ms it has to be sure by $going, at the end by $ended', () {
      final speech = Duration(milliseconds: ms);
      expect(rules.barAfter(speech), going);
      expect(rules.barAtEnd(speech), ended);
    });
  }
}
