import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  test('a language is its tag, however it is written', () {
    const language = SpokenLanguage('uz-Cyrl');
    expect(language, const SpokenLanguage('UZ_cyrl'));
    expect(language.hashCode, const SpokenLanguage('UZ_cyrl').hashCode);
    expect(language.tag, 'uz-Cyrl');
    expect(language, isNot(const SpokenLanguage('uz')));
    expect(language.base, const SpokenLanguage('uz'));
    expect(language.isSameBase(const SpokenLanguage('uz-Latn')), isTrue);
  });

  test('failures are told apart', () {
    const en = SpokenLanguage('en');
    const failures = [
      SpeechFailure.unavailable(),
      SpeechFailure.noModel(language: en),
      SpeechFailure.noModel(language: en, fetchFailed: true),
      SpeechFailure.languageUnknown(),
      SpeechFailure.languageNotSupported(en),
      SpeechFailure.languageNotSupported(),
      SpeechFailure.tooLong(Duration(minutes: 20)),
      SpeechFailure.noSpeech(),
      SpeechFailure.soundNotSupported(),
      SpeechFailure.unreachable(),
      SpeechFailure.tooMany(),
      SpeechFailure.failed(),
    ];
    expect({...failures}, hasLength(failures.length));
    // What broke is for a log, and no other failure.
    expect(const SpeechFailure.failed('a'), const SpeechFailure.failed('b'));
  });

  test('a download is a share of its bytes', () {
    expect(const SpeechDownload(received: 1, total: 4).share, 0.25);
    expect(const SpeechDownload(received: 1, total: 0).share, 0);
    expect(const SpeechDownload(received: 5, total: 4).share, 1);
  });

  test('a clip file is given back once', () async {
    var releases = 0;
    final file = ClipFile(
      read: () async => Uint8List(1),
      path: '/clip.ogg',
      onRelease: () async => releases++,
    );
    await file.release();
    await file.release();
    expect(releases, 1);
    expect('$file', isNot(contains('clip.ogg')));
  });

  group('the languages a person taps', () {
    const en = SpokenLanguage('en');
    const uz = SpokenLanguage('uz');
    const state = FakeSpeechModels.sample;

    test('the first one is alone, the last one gone detects again', () {
      expect(state.detectsLanguage, isTrue);
      final one = state.copyWith(chosen: state.toggled(en));
      expect(one.chosen, [en]);
      final two = one.copyWith(chosen: one.toggled(uz));
      expect(two.chosen, [en, uz]);
      expect(two.copyWith(chosen: two.toggled(en)).chosen, [uz]);
      expect(one.copyWith(chosen: one.toggled(en)).detectsLanguage, isTrue);
    });

    test('a file says whom it serves', () {
      expect(state.sharedWith(en), const [SpokenLanguage('de')]);
      expect(state.sharedWith(uz), isEmpty);
      expect(state.modelOf(const SpokenLanguage('uz-Cyrl'))?.id, 'own');
      expect(state.modelOf(const SpokenLanguage('xx')), isNull);
    });
  });
}
