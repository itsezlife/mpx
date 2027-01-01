import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';

void main() {
  group('a tag', () {
    for (final (tag, language, why) in <(String?, String?, String)>[
      ('ru', 'ru', 'a language alone'),
      ('en-US', 'en-US', 'with a region'),
      ('en_US', 'en-US', 'as older systems write it'),
      ('EN-us', 'en-US', 'in any case'),
      ('uz-Cyrl', 'uz-Cyrl', 'with a script'),
      ('uz-cyrl-uz', 'uz-Cyrl-UZ', 'with both'),
      ('zh_TW_#Hant', 'zh-Hant-TW', 'a script after the region'),
      ('sr-Latn-RS', 'sr-Latn-RS', 'with both, in the right case'),
      ('es-419', 'es-419', 'a region by number'),
      ('fil', 'fil', 'three letters'),
      ('iw', 'he', 'a retired code'),
      ('in_ID', 'id-ID', 'a retired code with a region'),
      ('ca-ES-valencia', 'ca-ES', 'a variant is left out'),
      ('es-ES_tradnl', 'es-ES', 'a sort order is left out'),
      ('hi-Translit', 'hi', 'a way of typing is left out'),
      ('hi_ZZ', 'hi', 'the region that is none'),
      ('en-US-u-hc-h12', 'en-US', 'an extension is left out'),
      ('en-x-abcd-gb', 'en', 'what follows an extension is no region'),
      (null, null, 'no answer'),
      ('', null, 'an empty one'),
      ('emoji', null, 'the emoji keyboard'),
      ('dictation', null, 'the system dictation'),
      ('zz', null, 'a layout of no language'),
      ('und', null, 'an unknown language'),
      ('mul', null, 'many languages at once'),
      ('zxx', null, 'no language'),
      ('mis', null, 'a language without a code'),
      ('qps-ploc', null, 'a made-up language'),
      ('x-private', null, 'a private tag'),
      ('e1', null, 'not a code'),
    ]) {
      test('$tag is $language: $why', () {
        final read = KeyboardReport(all: [?tag]).languages();
        expect(read.map((locale) => locale.toLanguageTag()), [?language]);
        expect(KeyboardReport(current: tag).languages(), read);
      });
    }
  });

  group('the order', () {
    const en = Locale('en', 'US');
    const ru = Locale('ru', 'RU');
    for (final (name, current, all, before, expected)
        in <(String, String?, List<String>, Locale?, List<Locale>)>[
          ('nothing', null, [], null, []),
          ('the one in use first', 'ru-RU', ['en-US', 'ru-RU'], null, [ru, en]),
          (
            'the system order, none in use',
            null,
            ['en-US', 'ru-RU'],
            null,
            [en, ru],
          ),
          ('one in use the list lacks', 'ru-RU', ['en-US'], null, [ru, en]),
          ('each once', 'en_US', ['en-US', 'ru-RU', 'en-us'], null, [en, ru]),
          (
            'emoji over the one before',
            'emoji',
            ['en-US', 'ru-RU'],
            ru,
            [ru, en],
          ),
          (
            'no field, after the one before',
            null,
            ['en-US', 'ru-RU'],
            ru,
            [ru, en],
          ),
          ('the one before was removed', null, ['en-US'], ru, [en]),
          (
            'both languages of a mixed keyboard',
            'ru-RU',
            ['ru-RU', 'en-US'],
            null,
            [ru, en],
          ),
          (
            'two regions are two',
            'en-GB',
            ['en-US', 'en-GB'],
            null,
            [const Locale('en', 'GB'), en],
          ),
        ]) {
      test(name, () {
        expect(
          KeyboardReport(current: current, all: all).languages(before: before),
          expected,
        );
      });
    }
  });
}
