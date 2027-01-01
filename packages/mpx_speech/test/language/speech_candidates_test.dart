import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

void main() {
  List<SpokenLanguage> read(String tags) => [
    for (final tag in tags.split(' '))
      if (tag.isNotEmpty) SpokenLanguage(tag),
  ];

  // Keyboards | app and system | last heard | keyboard on the screen.
  for (final (name, keyboards, app, last, isUp, expected) in [
    ('the keyboards, then the app', 'ru en', 'de', '', true, 'ru en de'),
    ('each language once', 'en-US en-GB ru_RU', 'ru', '', true, 'en-US ru_RU'),
    ('four at most', 'en ru de', 'fr es it', '', true, 'en ru de fr'),
    ('what is no language', 'emoji und ru', 'mul', '', true, 'ru'),
    ('last heard leads without a keyboard', 'en ru', '', 'ru', false, 'ru en'),
    ('but not against one', 'en ru', '', 'ru', true, 'en ru'),
    ('nothing known', '', '', '', false, ''),
    (
      'as models name them',
      'nb-NO iw zh-TW',
      'in',
      '',
      true,
      'no-Bokmål he zh-Hant id',
    ),
    ('spoken otherwise than written', 'zh-HK', '', '', true, 'yue'),
    ('a dialect of its own name', 'ckb', '', '', true, 'ku-Sorani'),
  ]) {
    test(name, () {
      expect(
        SpeechCandidates.of(
          keyboards: read(keyboards),
          app: read(app),
          lastHeard: last.isEmpty ? null : SpokenLanguage(last),
          isKeyboardUp: isUp,
        ),
        read(expected),
      );
    });
  }
}
