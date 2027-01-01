import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';

List<SpokenLanguage> _read(String tags) => [
  for (final tag in tags.split(' '))
    if (tag.isNotEmpty) SpokenLanguage(tag),
];

/// A router over models named by their languages; a star is on the device.
SpeechRouter _router(
  String models, {
  String candidates = '',
  String chosen = '',
  String variants = '',
  SpeechLanguageRules rules = const SpeechLanguageRules(),
}) => SpeechRouter(
  catalogue: SpeechModelCatalogue([
    for (final model in models.split(', '))
      if (model.isNotEmpty)
        SpeechModelEntry(
          FakeSpeechModelSource.file(
            model.replaceAll('*', ''),
            languages: model.replaceAll('*', '').split(' '),
          ),
          isHere: model.startsWith('*'),
        ),
  ]),
  candidates: _read(candidates),
  chosen: _read(chosen),
  variants: _read(variants),
  rules: rules,
);

String? _tell(SpeechRoute? route) =>
    route == null ? null : '${route.model.file.id} > ${route.language.tag}';

void main() {
  group('the score', () {
    // Models | language | others | each model's score | the best.
    for (final (models, language, others, scores, best) in [
      ('en ru', 'en', '', [2000], 'en ru'),
      ('en ru', 'de', 'en ru', [0], null),
      ('en ru, *en de', 'en', '', [2000, 2001], 'en de'),
      ('en ru uk, *en de', 'en', 'ru', [2010, 2001], 'en ru uk'),
      ('en ru uk, *en de', 'en', 'ru uk en-GB', [2020, 2001], 'en ru uk'),
      (
        'uz-Latn uz-Cyrl, *uz ru kk',
        'uz',
        'ru kk',
        [5000, 2021],
        'uz-Latn uz-Cyrl',
      ),
      ('zh, zh-Hans', 'zh-TW', '', [2000, 3000], 'zh-Hans'),
      ('en a, en b', 'en', '', [2000, 2000], 'en a'),
    ]) {
      test('$language with "$others" of $models: $scores', () {
        final catalogue = _router(models).catalogue;
        final spoken = SpokenLanguage(language);
        expect([
          for (final entry in catalogue.entries)
            entry.score(spoken, others: _read(others)),
        ], scores);
        expect(catalogue.best(spoken, others: _read(others))?.file.id, best);
      });
    }
  });

  group('live speech starts in', () {
    for (final (models, candidates, chosen, expected) in [
      ('en ru, fr de', 'de en', '', 'fr de > de'),
      ('en ru, fr de', 'ka en', '', 'en ru > en'),
      ('en ru, *fr de', 'ka', '', 'fr de > fr'),
      ('en ru, fr de', '', '', 'en ru > en'),
      ('en ru, fr de', 'de ru', 'en ru', 'en ru > ru'),
      ('en ru, fr de', 'ka', 'de', 'fr de > de'),
      ('uz-Latn uz-Cyrl', 'uz-Cyrl', '', 'uz-Latn uz-Cyrl > uz-Cyrl'),
      ('', 'en', '', null),
    ]) {
      test('$expected, of "$models" for "$candidates", chosen "$chosen"', () {
        expect(
          _tell(
            _router(models, candidates: candidates, chosen: chosen).start(),
          ),
          expected,
        );
      });
    }

    test('the variant that was picked', () {
      expect(
        _tell(
          _router(
            'uz-Latn uz-Cyrl',
            candidates: 'uz',
            variants: 'uz-Cyrl',
          ).start(),
        ),
        'uz-Latn uz-Cyrl > uz-Cyrl',
      );
    });
  });

  group('a close language', () {
    // Models | candidates | chosen | what may be heard.
    for (final (name, models, candidates, chosen, expected) in [
      ('without a keyboard is refused', '*en ru uk', 'en ru', '', 'en ru'),
      ('with one is not', '*en ru uk', 'uk ru', '', 'uk ru en'),
      ('English is never close', '*en ru uk', 'ru', '', 'ru en'),
      ('nor are others to English', '*en ru uk', 'en', '', 'en ru uk'),
      (
        'of another model here is heard',
        '*en ru uk, *fr de',
        'ru',
        '',
        'ru en fr de',
      ),
      (
        'of a model that is not here is not',
        '*en ru uk, fr de',
        'ru',
        '',
        'ru en',
      ),
      (
        'that was chosen is heard, and nothing else',
        '*en ru uk',
        'en ru',
        'uk',
        'uk',
      ),
    ]) {
      test(name, () {
        final router = _router(models, candidates: candidates, chosen: chosen);
        expect(router.audible, _read(expected).toSet());
        expect(router.isTold, router.audible.length > 1);
        for (final tag in ['en', 'ru', 'uk', 'fr', 'de']) {
          final language = SpokenLanguage(tag);
          expect(
            router.switchTo(language) != null,
            router.audible.contains(language),
            reason: tag,
          );
        }
      });
    }
  });

  test('a switch stays with the model, then takes one that is here, then the '
      'best', () {
    final router = _router(
      'en ru, *en de, en-US en-GB',
      candidates: 'en ru de',
    );
    String? to(String tag, [String? current]) => _tell(
      router.switchTo(
        SpokenLanguage(tag),
        current: current == null ? null : SpeechModelId(current),
      ),
    );
    expect(to('en', 'en ru'), 'en ru > en');
    expect(to('en'), 'en de > en');
    expect(to('ru', 'en de'), 'en ru > ru');
    expect(to('ka', 'en de'), isNull);
  });

  group('a clip', () {
    const second = Duration(seconds: 1);
    LanguageShares shares(
      Map<String, double> languages, {
      double other = 0,
      double noSpeech = 0,
    }) => LanguageShares(
      {
        for (final MapEntry(key: tag, value: share) in languages.entries)
          SpokenLanguage(tag): share,
      },
      other: other,
      noSpeech: noSpeech,
    );
    String tell(ClipRoute route) => switch (route) {
      ClipRoute$Found(:final route, :final isSure) =>
        '${_tell(route)}${isSure ? '' : '?'}',
      ClipRoute$Refused(:final failure) => '$failure',
    };
    const unknown = 'SpeechFailure.languageUnknown()';
    String unsupported([String? tag]) =>
        'SpeechFailure.languageNotSupported('
        '${tag == null ? null : 'SpokenLanguage($tag)'})';
    const models = '*en ru uk, fr de';

    for (final (name, heard, speech, expected) in [
      ('sure, here', shares({'uk': 0.6}), second, 'en ru uk > uk'),
      ('sure, to fetch', shares({'de': 0.6}), second, 'fr de > de'),
      ('sure, no model', shares({'ka': 0.9}), second, unsupported('ka')),
      (
        'unsure, the likeliest here',
        shares({'de': 0.5, 'ru': 0.2, 'uk': 0.3}),
        second,
        'en ru uk > uk?',
      ),
      (
        'unsure, none here',
        shares({'de': 0.5, 'ru': 0.09}),
        second,
        unsupported(),
      ),
      (
        'another language',
        shares({'ru': 0.3}, other: 0.7),
        second,
        unsupported(),
      ),
      (
        'too little speech',
        shares({'de': 1}),
        const Duration(milliseconds: 499),
        'en ru uk > ru?',
      ),
      (
        'nobody speaks',
        shares({'de': 0.1}, noSpeech: 0.9),
        second,
        'en ru uk > ru?',
      ),
      ('no identifier', null, second, 'en ru uk > ru?'),
    ]) {
      test(name, () {
        expect(
          tell(_router(models, candidates: 'ru').clip(heard, speech: speech)),
          expected,
        );
      });
    }

    test('without a model', () {
      expect(tell(_router('').clip(null, speech: second)), unknown);
    });

    test('is not limited to what was chosen', () {
      expect(
        tell(
          _router(
            models,
            chosen: 'en',
          ).clip(shares({'uk': 0.9}), speech: second),
        ),
        'en ru uk > uk',
      );
    });

    test('unsure, a host may have its model fetched', () {
      expect(
        tell(
          _router(
            models,
            rules: const SpeechLanguageRules().copyWith(fetchesForUnsure: true),
          ).clip(shares({'de': 0.5}), speech: second),
        ),
        'fr de > de?',
      );
    });
  });
}
