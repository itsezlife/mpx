import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';

void main() {
  SpeechModelFile file(String id, String languages, {int version = 1}) =>
      FakeSpeechModelSource.file(
        id,
        languages: languages.split(' '),
        version: version,
      );
  List<String> offered(
    List<SpeechModelFile> listed, {
    List<SpeechModelFile> installed = const [],
    int? engineVersion,
  }) => [
    for (final entry in SpeechModelCatalogue.of(
      listed: listed,
      installed: installed,
      engineVersion: engineVersion,
    ).entries)
      entry.file.id,
  ];

  group('what is offered', () {
    for (final (name, listed, expected) in [
      ('two for different languages', ['en ru', 'fr de'], ['0', '1']),
      ('one inside a larger one goes', ['id', 'id ms'], ['1']),
      (
        'one with more ways to write a language',
        ['en uz', 'uz-Latn uz-Cyrl'],
        ['0', '1'],
      ),
      (
        'the same, its other language served too',
        ['uz', 'uz-Latn uz-Cyrl', 'id'],
        ['1', '2'],
      ),
      (
        'covered by two together, none better',
        ['en ru', 'en fr', 'ru de'],
        ['0', '1', '2'],
      ),
      ('a named way is better than none', ['zh', 'zh-Hans'], ['1']),
    ]) {
      test(name, () {
        expect(
          offered([
            for (final (i, languages) in listed.indexed) file('$i', languages),
          ]),
          expected,
        );
      });
    }

    test('the newest of a line, and none for a newer engine', () {
      final files = [
        file('old', 'en ru', version: 8),
        file('new', 'ru en', version: 9),
        file('next', 'en ru', version: 11),
      ];
      expect(offered(files), ['next']);
      expect(offered(files, engineVersion: 10), ['new']);
    });

    test('an installed one the list has no more stays, at the end', () {
      expect(
        offered(
          [file('en-ru-uk', 'en ru uk')],
          installed: [
            file('en-ru', 'en ru'),
            FakeSpeechModelSource.sample.first,
          ],
        ),
        ['en-ru-uk', 'en-ru'],
      );
    });

    test('nothing of the pinned list is superfluous', () {
      final recognisers = PinnedSpeechModels.files.where(
        (file) => file.kind == SpeechModelKind.recogniser,
      );
      expect(
        offered(PinnedSpeechModels.files),
        recognisers.map((file) => file.id),
      );
      expect(recognisers, hasLength(37));
    });
  });

  group('which model serves a language', () {
    // Quality 1000 a step, 10 for another language that is spoken, 1 when it
    // is here.
    for (final (name, models, here, language, others, expected) in [
      ('none', ['en'], '', 'fr', '', null),
      ('the first of equals', ['en ru', 'en fr'], '', 'en', '', 0),
      ('one that is here', ['en ru', 'en fr'], '1', 'en', '', 1),
      (
        'one that knows the others, before one that is here',
        ['en ru', 'en fr'],
        '0',
        'en',
        'fr',
        1,
      ),
      (
        'a better one, before one that knows the others',
        ['uz en ru', 'uz-Latn uz-Cyrl'],
        '0',
        'uz',
        'en ru',
        1,
      ),
      (
        'a region or a script makes no difference',
        ['en', 'sr sr-Latn'],
        '',
        'sr_RS',
        '',
        1,
      ),
    ]) {
      test(name, () {
        final entries = [
          for (final (i, languages) in models.indexed)
            SpeechModelEntry(
              file('$i', languages),
              isHere: here.split(' ').contains('$i'),
            ),
        ];
        expect(
          SpeechModelCatalogue(entries).best(
            SpokenLanguage(language),
            others: [
              for (final tag in others.split(' '))
                if (tag.isNotEmpty) SpokenLanguage(tag),
            ],
          ),
          expected == null ? isNull : entries[expected],
        );
      });
    }

    test('the score is what the table says', () {
      final entry = SpeechModelEntry(
        file('m', 'uz-Latn uz-Cyrl en ru'),
        isHere: true,
      );
      expect(
        entry.score(
          const SpokenLanguage('uz'),
          others: const [
            SpokenLanguage('uz'),
            SpokenLanguage('en-US'),
            SpokenLanguage('en-GB'),
            SpokenLanguage('ru'),
            SpokenLanguage('fr'),
          ],
        ),
        5021,
      );
      expect(entry.score(const SpokenLanguage('en')), 2001);
      expect(entry.score(const SpokenLanguage('fr')), 0);
    });
  });

  group('the tag a language is written with', () {
    for (final (languages, language, picked, expected) in [
      ('uz-Latn uz-Latin-Russian uz-Cyrl', 'uz', '', 'uz-Latn'),
      ('uz-Latn uz-Latin-Russian uz-Cyrl', 'uz', 'uz-cyrl', 'uz-Cyrl'),
      ('uz-Latn uz-Latin-Russian uz-Cyrl', 'uz-Cyrl-UZ', '', 'uz-Cyrl'),
      ('zh-Hans zh-Hant', 'zh_Hant_TW', '', 'zh-Hant'),
      ('sr-Latn sr', 'sr-RS', '', 'sr'),
      ('sr-Latn sr', 'sr', 'uz-Cyrl', 'sr'),
      ('en ru', 'fr', '', null),
    ]) {
      test('$language of $languages, picked "$picked"', () {
        expect(
          SpeechModelEntry(file('m', languages), isHere: false)
              .tagOf(SpokenLanguage(language), picked: [SpokenLanguage(picked)])
              ?.tag,
          expected,
        );
      });
    }
  });
}
