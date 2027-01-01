import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/src/recognizer/tinyasr_link.dart';
import 'package:tinyasr/src/recognizer/tinyasr_message.dart';
import 'package:tinyasr/src/recognizer/tinyasr_recognizer_client.dart';
import 'package:tinyasr/testing.dart';
import 'package:tinyasr/tinyasr.dart';

import '../support/recognizer_harness.dart';
import '../support/speech_fixtures_vm.dart';

void main() {
  for (final asBytes in [false, true]) {
    final fixtures = SpeechFixtures$VM(asBytes: asBytes);
    group('over models as ${asBytes ? 'bytes' : 'files'}', () {
      TinyasrRecognizerContract.run(
        () => ModelsHarness.open(
          fixtures,
          () => TinyasrRecognizer(threads: asBytes ? 1 : 3),
        ),
        skip: () => fixtures.missing,
      );
    });
  }

  test('an isolate without models is there and refuses them', () async {
    final recognizer = TinyasrRecognizer();
    addTearDown(recognizer.close);
    expect(await recognizer.availability(), isA<TinyasrAvailable>());
    await expectLater(
      recognizer.loadModels(
        recognizer: TinyasrModelData.bytes(Uint8List(100)),
        voiceDetector: const TinyasrModelData.file('/nowhere'),
      ),
      throwsA(isA<TinyasrException>()),
    );
  });

  test('refuses threads and cores there cannot be', () {
    expect(() => TinyasrRecognizer(threads: 0), throwsArgumentError);
    expect(() => TinyasrRecognizer(cores: {-1}), throwsArgumentError);
  });

  test(
    'an isolate that does not start is a library that is not there this time',
    () async {
      TinyasrRecognizer start({required bool hasLibrary}) =>
          TinyasrRecognizerClient(
            () async => throw StateError('no more isolates'),
            hasLibrary: () => hasLibrary,
          );
      Matcher unavailable({required bool mayOpenLater}) =>
          isA<TinyasrUnavailable>().having(
            (answer) => answer.mayOpenLater,
            'mayOpenLater',
            mayOpenLater,
          );
      expect(
        await start(hasLibrary: false).availability(),
        unavailable(mayOpenLater: false),
      );
      final recognizer = start(hasLibrary: true);
      expect(await recognizer.availability(), unavailable(mayOpenLater: true));
      await expectLater(
        recognizer.loadModels(
          recognizer: const TinyasrModelData.file('a'),
          voiceDetector: const TinyasrModelData.file('b'),
        ),
        throwsA(isA<TinyasrException>()),
      );
      await recognizer.close();
    },
  );

  test('an isolate that is lost fails what runs and what is asked', () async {
    final link = _LostLink();
    final recognizer = TinyasrRecognizerClient(() async => link);
    final models = await recognizer.loadModels(
      recognizer: const TinyasrModelData.file('a'),
      voiceDetector: const TinyasrModelData.file('b'),
    );
    final run = models.startLive(language: 'ru');
    final asked = recognizer.availability();
    await pumpEventQueue();
    link.lose('gone');
    final gone = isA<TinyasrFailed>().having(
      (e) => e.reason.message,
      'message',
      'gone',
    );
    expect(await run.events.toList(), [gone]);
    await run.cancel();
    expect(await asked, isA<TinyasrUnavailable>());
    expect(await models.startLive(language: 'ru').events.toList(), [gone]);
    await models.unload();
    await recognizer.close();
  });
}

/// Loads models and answers nothing else.
final class _LostLink implements TinyasrLink {
  late void Function(String reason) lose;
  late void Function(TinyasrReply reply) _reply;

  @override
  void listen({
    required void Function(TinyasrReply reply) onReply,
    required void Function(String reason) onLost,
  }) {
    _reply = onReply;
    lose = onLost;
  }

  @override
  void send(TinyasrRequest request) {
    if (request case TinyasrLoad(:final id)) {
      _reply(TinyasrLoaded(id, languages: const ['ru'], chunk: Duration.zero));
    }
  }

  @override
  TinyasrModelData ship(TinyasrModelData model) => model;

  @override
  Future<void> end() async {}
}
