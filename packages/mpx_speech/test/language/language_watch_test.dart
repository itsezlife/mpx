import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';

const _en = SpokenLanguage('en');
const _ru = SpokenLanguage('ru');

Duration _ms(int value) => Duration(milliseconds: value);

LanguageShares _shares(double en, {double ru = 0, double other = 0}) =>
    LanguageShares({_en: en, _ru: ru}, other: other);

void main() {
  /// When the identifier is asked, by the speech there is at each look.
  List<int> askedAt(List<int> speech, {bool isWriting = true}) {
    final watch = LanguageWatch();
    return [
      for (final (i, ms) in speech.indexed)
        if (watch.isDue(
          sound: _ms(700 * (i + 1)),
          speech: _ms(ms),
          isWriting: isWriting,
        ))
          ms,
    ];
  }

  test('without a pause it is asked at each bar', () {
    expect(askedAt([for (var ms = 700; ms <= 14000; ms += 700) ms]), [
      1400,
      2100,
      5600,
      10500,
    ]);
  });

  test('in a pause it is asked once, and again after more speech', () {
    expect(askedAt([700, 1400, 2100, 2800, 2850, 2850, 2850, 3500, 3500]), [
      1400,
      2100,
      2850,
      3500,
    ]);
  });

  test('hardly any new speech is no reason to ask again', () {
    expect(askedAt([700, 1400, 1450, 1450]), [1400]);
  });

  test('a word or two are asked about after a longer pause, while nothing is '
      'written', () {
    const word = [600, 600, 600, 600, 600, 600];
    expect(askedAt(word, isWriting: false), [600]);
    expect(askedAt(word), isEmpty);
    expect(askedAt([200, 200, 200, 200, 200], isWriting: false), isEmpty);
  });

  test('it waits for new sound', () {
    final watch = LanguageWatch();
    bool isDue(int sound) =>
        watch.isDue(sound: _ms(sound), speech: _ms(sound), isWriting: true);
    expect(isDue(900), isFalse);
    expect(isDue(1399), isFalse);
    expect(isDue(1400), isTrue);
  });

  test('it is not asked about more speech than it takes', () {
    expect(askedAt([30000, 31000, 31000, 40000]), [30000]);
  });

  // Speech | shares of en and ru | sure of before | what it makes of it.
  for (final (ms, en, ru, before, expected) in [
    (1000, 0.84, 0.0, null, null),
    (1000, 0.85, 0.0, null, _en),
    (2000, 0.75, 0.0, null, _en),
    (5000, 0.59, 0.0, null, null),
    (5000, 0.60, 0.0, null, _en),
    (10000, 0.50, 0.4, null, _en),
    (10000, 0.21, 0.79, _en, null),
    (10000, 0.20, 0.80, _en, _ru),
    (1000, 0.16, 0.84, _en, null),
    (10000, 0.50, 0.4, _en, _en),
    (700, 0.60, 0.0, null, _en),
    (700, 0.59, 0.0, null, null),
  ]) {
    test('after $ms ms, en $en and ru $ru, sure of $before before: '
        '$expected', () {
      final watch = LanguageWatch();
      if (before != null) watch.judge(_shares(1), speech: _ms(1000));
      expect(watch.judge(_shares(en, ru: ru), speech: _ms(ms)), expected);
      expect(watch.confirmed, expected ?? before);
    });
  }

  test('another language than all of them changes nothing', () {
    final watch = LanguageWatch();
    expect(watch.judge(_shares(0.1, other: 0.9), speech: _ms(10000)), isNull);
  });

  group('at the end', () {
    test('less has to do, and the last answer counts', () {
      final watch = LanguageWatch()
        ..isDue(sound: _ms(1500), speech: _ms(1500), isWriting: true);
      expect(watch.judge(_shares(0.7), speech: _ms(1500)), isNull);
      expect(watch.isDueAtEnd(speech: _ms(1500)), isFalse);
      expect(watch.atEnd(speech: _ms(1500)), _en);
    });

    test('more speech is asked about', () {
      final watch = LanguageWatch()
        ..isDue(sound: _ms(1500), speech: _ms(1500), isWriting: true);
      expect(watch.isDueAtEnd(speech: _ms(1700)), isTrue);
      expect(
        watch.atEnd(speech: _ms(1700), shares: _shares(0.2, ru: 0.6)),
        _ru,
      );
    });

    test('a language it was sure of stays', () {
      final watch = LanguageWatch()..judge(_shares(0.9), speech: _ms(1000));
      expect(watch.isDueAtEnd(speech: _ms(5000)), isFalse);
      expect(watch.atEnd(speech: _ms(5000)), _en);
    });

    test('too little says nothing', () {
      final watch = LanguageWatch();
      expect(watch.isDueAtEnd(speech: _ms(400)), isFalse);
      expect(watch.atEnd(speech: _ms(400), shares: _shares(1)), isNull);
      expect(watch.atEnd(speech: _ms(900)), isNull);
    });
  });
}
