import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/src/keyboard/browser_keyboard_source.dart';
import 'package:mpx_core/src/keyboard/channel_keyboard_source.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';
import 'package:mpx_core/src/keyboard/windows_keyboard_source.dart';
import 'package:mpx_core/testing.dart';

import 'fake_native_keyboards.dart';

/// Answers when a test says so.
final class _SlowSource implements KeyboardSource {
  final List<Completer<KeyboardReport?>> asked = [];
  void Function()? listener;

  @override
  Future<KeyboardReport?> read() {
    final answer = Completer<KeyboardReport?>();
    asked.add(answer);
    return answer.future;
  }

  @override
  set onChange(void Function()? listener) => this.listener = listener;

  @override
  void close() => listener = null;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  const en = Locale('en', 'US');
  const ru = Locale('ru', 'RU');

  List<String> tagsOf(List<Locale> languages) => [
    for (final language in languages) language.toLanguageTag(),
  ];

  group('FakeKeyboardLanguages', () {
    KeyboardLanguagesContract.run(() {
      final languages = FakeKeyboardLanguages();
      return KeyboardLanguagesHarness(
        languages: languages,
        install: languages.install,
      );
    });

    test('goes over to another keyboard', () {
      final languages = FakeKeyboardLanguages([en, ru])..switchTo(ru);
      expect(languages.value, [ru, en]);
    });
  });

  group('over the native side', () {
    late FakeNativeKeyboards native;
    setUp(() => native = FakeNativeKeyboards());
    tearDown(() => native.close());

    PlatformKeyboardLanguages open() => PlatformKeyboardLanguages.over(
      ChannelKeyboardSource(channel: native.channel),
    );

    KeyboardLanguagesContract.run(
      () => KeyboardLanguagesHarness(
        languages: open(),
        install: (languages) => native.install(
          languages.isEmpty ? null : tagsOf(languages).first,
          tagsOf(languages),
        ),
      ),
    );

    test('knows the keyboards without a change of them', () async {
      await native.install('ru-RU', ['en-US', 'ru-RU']);
      final languages = open();
      addTearDown(languages.dispose);
      await pumpEventQueue();
      expect(languages.value, [ru, en]);
    });

    test('takes what an Android keyboard types, by either name', () async {
      Map<String, String> subtype(String mode, {String? tag, String? old}) => {
        'mode': mode,
        'tag': tag ?? '',
        'locale': old ?? '',
      };
      final russian = subtype('keyboard', old: 'ru_RU');
      await native.install(russian, [
        subtype('keyboard', tag: 'en-US', old: 'en_US'),
        russian,
        subtype('voice', tag: 'fr-FR'),
        subtype('keyboard', old: 'zz'),
        subtype('keyboard'),
      ]);
      final languages = open();
      addTearDown(languages.dispose);
      await pumpEventQueue();
      expect(languages.value, [ru, en]);
    });

    test('emoji leave the language before them first', () async {
      const all = ['en-US', 'ru-RU', 'emoji'];
      await native.install('ru-RU', all);
      final languages = open();
      addTearDown(languages.dispose);
      await pumpEventQueue();
      var told = 0;
      languages.addListener(() => told++);
      await native.install('emoji', all);
      await pumpEventQueue();
      await native.install(null, all);
      await pumpEventQueue();
      expect(languages.value, [ru, en]);
      expect(told, 0);
    });

    test('reads the settings again when the app comes back', () async {
      final languages = open();
      addTearDown(languages.dispose);
      await pumpEventQueue();
      native
        ..current = 'en-US'
        ..all = ['en-US'];
      const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(binding.handleAppLifecycleStateChanged);
      await pumpEventQueue();
      expect(languages.value, [en]);
    });

    test('a refusal is reported without a language, and what was known '
        'stays', () async {
      final events = RecordingDiagnostics.install();
      await native.install('en-US', ['en-US']);
      final languages = open();
      addTearDown(languages.dispose);
      await pumpEventQueue();
      native.refusal = PlatformException(code: 'refused');
      await native.install('ru-RU', ['ru-RU']);
      await pumpEventQueue();
      expect(languages.value, [en]);
      expect(events.events, [
        isMpxEvent(
          level: MpxEventLevel.warning,
          op: KeyboardOp.readFailed,
          error: isA<PlatformException>(),
        ),
      ]);
    });

    test('watches from the first read until it is disposed', () async {
      final languages = open();
      await pumpEventQueue();
      expect(native.isWatched, isTrue);
      languages.dispose();
      await pumpEventQueue();
      expect(native.isWatched, isFalse);
    });

    test('one that was replaced does not end the watch of the next', () async {
      final before = open();
      final after = open();
      addTearDown(after.dispose);
      await pumpEventQueue();
      before.dispose();
      await pumpEventQueue();
      expect(native.isWatched, isTrue);
      await native.install('en-US', ['en-US']);
      await pumpEventQueue();
      expect(after.value, [en]);
    });

    test('is empty where no native side answers', () async {
      RecordingDiagnostics.install();
      final languages = PlatformKeyboardLanguages.over(ChannelKeyboardSource());
      await pumpEventQueue();
      expect(languages.value, isEmpty);
      languages.dispose();
      await pumpEventQueue();
    });
  });

  group('over the layouts of Windows', () {
    late KeyboardReport report;
    setUp(() => report = const KeyboardReport());

    KeyboardLanguagesContract.run(
      () => KeyboardLanguagesHarness(
        languages: PlatformKeyboardLanguages.over(
          WindowsKeyboardSource(() => report),
        ),
        install: (languages) async {
          report = KeyboardReport(
            current: tagsOf(languages).firstOrNull,
            all: tagsOf(languages),
          );
          await simulateKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await simulateKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        },
      ),
    );

    test('takes no key from the app', () async {
      final languages = PlatformKeyboardLanguages.over(
        WindowsKeyboardSource(() => report),
      );
      addTearDown(languages.dispose);
      expect(await simulateKeyDownEvent(LogicalKeyboardKey.keyA), isFalse);
      await simulateKeyUpEvent(LogicalKeyboardKey.keyA);
    });
  });

  group('over the languages of a browser', () {
    KeyboardLanguagesContract.run(() {
      final dispatcher = binding.platformDispatcher..localesTestValue = [];
      return KeyboardLanguagesHarness(
        languages: PlatformKeyboardLanguages.over(BrowserKeyboardSource()),
        install: (languages) => dispatcher.localesTestValue = languages,
        dispose: dispatcher.clearLocalesTestValue,
      );
    });
  });

  test('an answer that comes late does not undo a later one', () async {
    final source = _SlowSource();
    final languages = PlatformKeyboardLanguages.over(source);
    addTearDown(languages.dispose);
    source.listener!();
    source.asked[1].complete(const KeyboardReport(all: ['ru-RU']));
    await pumpEventQueue();
    source.asked[0].complete(const KeyboardReport(all: ['en-US']));
    await pumpEventQueue();
    expect(languages.value, [ru]);
  });

  test('has nothing to say on Linux', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(KeyboardSource.ofPlatform(), isNull);
    final languages = PlatformKeyboardLanguages();
    expect(languages.value, isEmpty);
    languages.dispose();
  }, skip: kIsWeb);
}
