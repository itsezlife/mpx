import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/keyboard/keyboard_languages.dart';

/// What a [KeyboardLanguages] contract run needs besides the languages.
final class KeyboardLanguagesHarness {
  /// Creates a harness around [languages], of a user without a keyboard.
  const KeyboardLanguagesHarness({
    required this.languages,
    required this.install,
    this.dispose,
  });

  /// The languages under test.
  final KeyboardLanguages languages;

  /// Makes the user's keyboards those of these languages, the first in use.
  final FutureOr<void> Function(List<Locale> languages) install;

  /// Releases what the harness made besides [languages].
  final FutureOr<void> Function()? dispose;
}

/// The contract every [KeyboardLanguages] meets; see its documentation.
abstract final class KeyboardLanguagesContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<KeyboardLanguagesHarness> Function() create) {
    group('KeyboardLanguages contract', () {
      const en = Locale('en', 'US');
      const ru = Locale('ru', 'RU');
      const uz = Locale.fromSubtags(languageCode: 'uz', scriptCode: 'Cyrl');

      late KeyboardLanguagesHarness harness;
      late List<List<Locale>> told;

      setUp(() async {
        harness = await create();
        told = [];
        harness.languages.addListener(() => told.add(harness.languages.value));
        await pumpEventQueue();
      });
      tearDown(() async {
        harness.languages.dispose();
        await harness.dispose?.call();
      });

      Future<void> install(List<Locale> languages) async {
        await harness.install(languages);
        await pumpEventQueue();
      }

      test('is empty while nothing is known', () {
        expect(harness.languages.value, isEmpty);
        expect(told, isEmpty);
      });

      test('tells the languages, that of the keyboard in use first', () async {
        await install([ru, en, uz]);
        expect(harness.languages.value, [ru, en, uz]);
        expect(told, [
          [ru, en, uz],
        ]);
      });

      test('tells when another keyboard is used', () async {
        await install([en, ru]);
        await install([ru, en]);
        expect(told, [
          [en, ru],
          [ru, en],
        ]);
      });

      test('has each language once', () async {
        await install([en, ru, en]);
        expect(harness.languages.value, [en, ru]);
      });

      test('does not tell the same again', () async {
        await install([en, ru]);
        await install([en, ru]);
        expect(told, hasLength(1));
      });

      test('is empty again once the last one is gone', () async {
        await install([en]);
        await install([]);
        expect(harness.languages.value, isEmpty);
        expect(told, hasLength(2));
      });

      test('gives a list nobody can change', () async {
        await install([en]);
        expect(() => harness.languages.value.add(ru), throwsUnsupportedError);
      });

      test('disposed, it tells nothing and keeps what it knew', () async {
        await install([en]);
        harness.languages.dispose();
        harness.languages.dispose();
        await install([ru]);
        expect(harness.languages.value, [en]);
        expect(told, hasLength(1));
      });
    });
  }
}
