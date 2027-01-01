import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/src/testing/fake_tinyasr_binding.dart';
import 'package:tinyasr/tinyasr.dart';

void main() {
  late FakeTinyasrBinding binding;
  late TinyasrLibrary library;

  setUp(() => library = TinyasrLibrary.over(binding = FakeTinyasrBinding()));
  tearDown(() => expect(binding.blocks, 0, reason: 'memory was not released'));

  TinyasrModels load() => library.loadModels(
    recognizer: const TinyasrModelData.file('ru.tzf'),
    voiceDetector: const TinyasrModelData.file('vad.onnx'),
  );

  Matcher failure(TinyasrFault fault, [Object? message = anything]) => throwsA(
    isA<TinyasrException>()
        .having((e) => e.fault, 'fault', fault)
        .having((e) => e.message, 'message', message),
  );

  group('a load', () {
    test('leaves two files to the library and passes bytes as they are', () {
      load();
      expect(binding.calls, ['load_file ru.tzf vad.onnx']);
      library.loadModels(
        recognizer: TinyasrModelData.bytes(Uint8List(100)),
        voiceDetector: const TinyasrModelData.file('vad.onnx'),
      );
      expect(binding.calls.last, 'load 100 16');
    });

    for (final (reason, fault) in [
      ('model file: truncated', TinyasrFault.recognizer),
      ('no recognizer model', TinyasrFault.recognizer),
      ('no VAD model', TinyasrFault.voiceDetector),
      ('vad file: cannot read', TinyasrFault.voiceDetector),
      ('ONNX model: truncated', TinyasrFault.voiceDetector),
      ('silero_vad.onnx: weights not found', TinyasrFault.voiceDetector),
    ]) {
      test('refused with "$reason" blames the ${fault.name}', () {
        binding.refusal = reason;
        expect(load, failure(fault, reason));
      });
    }

    test('refused without a reason is a failure all the same', () {
      binding
        ..refusal = 'never told'
        ..refusesSilently = true;
      expect(load, failure(TinyasrFault.recognizer, isNot(contains('*'))));
    });

    test('tells the languages and the chunk', () {
      final models = load();
      expect(models.languages, ['en', 'ru']);
      expect(models.chunk, const Duration(milliseconds: 320));
    });
  });

  group('lifetimes', () {
    for (final (name, start) in [
      ('session', (TinyasrModels m) => m.startSession(language: 'ru').close),
      ('file', (TinyasrModels m) => m.startFile(language: 'ru').close),
    ]) {
      test('models with an open $name cannot go or change', () {
        final models = load();
        final close = start(models);
        expect(models.close, throwsStateError);
        expect(() => models.setThreads(2), throwsStateError);
        expect(() => models.setParagraphs(null), throwsStateError);
        close();
        close();
        models
          ..setThreads(2)
          ..close()
          ..close();
        expect(binding.models, isEmpty);
        expect(binding.runs, isEmpty);
      });
    }

    test('nothing works after a close', () {
      final models = load();
      final session = models.startSession(language: 'ru')..close();
      final file = models.startFile(language: 'ru')..close();
      models.close();
      for (final call in <void Function()>[
        () => session.push(Float32List(1)),
        session.finish,
        () => session.setContext(null),
        () => file.push(Float32List(1)),
        file.finish,
        file.next,
        () => file.position,
        () => file.progress,
        () => models.startSession(language: 'ru'),
        () => models.startFile(language: 'ru'),
        () => models.setThreads(1),
        () => models.setParagraphs(null),
      ]) {
        expect(call, throwsStateError);
      }
    });

    test('two sets of models do not hold each other', () {
      final one = load();
      final other = load();
      one.startSession(language: 'ru');
      other.close();
      expect(other.isClosed, isTrue);
      expect(one.isClosed, isFalse);
    });
  });

  group('a live session', () {
    test('tells what the library wrote', () {
      final session = load().startSession(language: 'ru');
      binding
        ..pushes.add(r'''
[{"type":"partial",
  "open":[{"text":"При\"вет","start":0.52,"end":0.90}],
  "tail":[]},
 {"type":"from the future","x":1},
 {"type":"eou","at":3.10,"p":0.930}]''')
        ..finished =
            '[{"type":"commit","words":[{"text":"字","start":0.00,"end":0.29,'
            '"join":true}]},{"type":"replace","words":[]}]';
      expect(session.push(Float32List(1600)), const [
        TinyasrProvisional(
          open: [
            TinyasrWord(
              'При"вет',
              start: Duration(milliseconds: 520),
              end: Duration(milliseconds: 900),
            ),
          ],
          tail: [],
        ),
        TinyasrPhraseEnd(at: Duration(milliseconds: 3100), probability: .93),
      ]);
      expect(session.push(Float32List(0)), isEmpty);
      expect(session.finish(), const [
        TinyasrCommitted([
          TinyasrWord(
            '字',
            start: Duration.zero,
            end: Duration(milliseconds: 290),
            isJoined: true,
          ),
        ]),
        TinyasrReplaced([]),
      ]);
    });

    test('in a language the model lacks is refused with the reason', () {
      expect(
        () => load().startSession(language: 'de'),
        failure(TinyasrFault.language, 'not its language'),
      );
      expect(binding.runs, isEmpty);
    });

    test('takes a context, and none', () {
      load().startSession(language: 'ru')
        ..setContext(const TinyasrContext(title: 'Анна', score: 2))
        ..setContext(null);
      expect(binding.calls.skip(2), [
        'set_context Анна null null 2.0',
        'set_context null null null 0.0',
      ]);
    });
  });

  test('a file is heard piece by piece', () {
    final file = load().startFile(language: 'ru')..push(Float32List(24000));
    expect(file.next(), hasLength(1));
    expect(file.position, const Duration(seconds: 1));
    expect(file.next(), isNull);
    file.finish();
    expect(TinyasrWord.textOf(file.next()!), '1');
    expect(file.next(), isNull);
    expect(file.progress, 1);
  });

  group('refuses before the call', () {
    test('sound that is not numbers', () {
      final models = load();
      for (final bad in [double.nan, double.infinity]) {
        final samples = Float32List.fromList([0, bad]);
        expect(
          () => models.startSession(language: 'ru').push(samples),
          throwsArgumentError,
        );
        expect(
          () => models.startFile(language: 'ru').push(samples),
          throwsArgumentError,
        );
      }
      expect(binding.calls, isNot(contains(startsWith('session_push'))));
    });

    test('numbers out of range and texts with a zero', () {
      final models = load();
      for (final call in <void Function()>[
        () => models.startSession(language: 'ru', beam: -1),
        () => models.startSession(language: 'ru', beam: 1 << 32),
        () => models.startFile(language: 'ru', beam: 65),
        () => models.startFile(language: 'ru\u0000en'),
        () => models.setThreads(0),
        () => models.setThreads(65),
        () => models
            .startFile(language: 'ru')
            .setContext(const TinyasrContext(title: 'a\u0000b')),
        () => models
            .startFile(language: 'ru')
            .setContext(const TinyasrContext(title: 'a', score: double.nan)),
      ]) {
        expect(call, throwsArgumentError);
      }
    });

    test('an empty paragraph model, which would turn paragraphs off', () {
      final models = load();
      expect(
        () => models.setParagraphs(TinyasrModelData.bytes(Uint8List(0))),
        failure(TinyasrFault.paragraphs),
      );
      expect(
        () => models.setParagraphs(const TinyasrModelData.file('')),
        failure(TinyasrFault.paragraphs),
      );
      models.setParagraphs(null);
      expect(binding.calls.last, 'set_para 0');
    });
  });

  test('words make a text with breaks and joined characters', () {
    TinyasrWord word(String text, {bool isJoined = false}) => TinyasrWord(
      text,
      start: Duration.zero,
      end: Duration.zero,
      isJoined: isJoined,
    );
    expect(
      TinyasrWord.textOf([
        word('Раз,'),
        word('два.'),
        word('\n', isJoined: true),
        word('Три.', isJoined: true),
        word('四'),
        word('五', isJoined: true),
      ]),
      'Раз, два.\nТри. 四五',
    );
  });
}
