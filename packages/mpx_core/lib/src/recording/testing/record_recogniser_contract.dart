import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_recogniser.dart';
import 'package:mpx_core/src/speech/live_speech.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';

/// What a [RecordRecogniser] contract run needs.
final class RecordRecogniserHarness {
  /// Creates a harness around [recogniser].
  const RecordRecogniserHarness({
    required this.recogniser,
    required this.speech,
    this.language = const SpokenLanguage('en'),
    this.hears,
    this.holdModel,
    this.releaseModel,
    this.withholdModel,
    this.breakDown,
    this.settle = pumpEventQueue,
    this.dispose,
  });

  /// The recogniser under test.
  final RecordRecogniser recogniser;

  /// A sound in which something is said.
  final List<Float32List> speech;

  /// The language it is said in.
  final SpokenLanguage language;

  /// Runs once the recogniser has [speech] and may write; a fake says its text
  /// here.
  final void Function()? hears;

  /// Keeps the model of the next listening away until [releaseModel]; null
  /// when a run cannot do that, which skips the test of it.
  final void Function()? holdModel;

  /// Lets the model arrive that [holdModel] kept away, or that was asked for
  /// after [withholdModel].
  final void Function()? releaseModel;

  /// Has the model of the next listening missing, and not fetched without being
  /// asked for; null when a run cannot do that, which skips the tests of it.
  final void Function()? withholdModel;

  /// Has the recogniser fail while it listens; null when a run cannot do that.
  final void Function()? breakDown;

  /// Lets the recogniser work until it has nothing to do.
  final Future<void> Function() settle;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [RecordRecogniser] meets; see the documentation of
/// [RecordListening].
abstract final class RecordRecogniserContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RecordRecogniserHarness> Function() create) {
    group('RecordRecogniser contract', () {
      late RecordRecogniserHarness harness;
      late RecordListening listening;
      late List<LiveSpeech> told;

      LiveSpeech now() => listening.speech.value;

      void listen() {
        listening = harness.recogniser.listen(
          'owner',
          languages: [harness.language],
        );
        told = [now()];
        listening.speech.addListener(() => told.add(now()));
      }

      setUp(() async {
        harness = await create();
        listen();
      });
      tearDown(() async {
        listening.letGo();
        await harness.dispose?.call();
      });

      Future<void> hear() async {
        harness.speech.forEach(listening.hear);
        await harness.settle();
      }

      Future<void> write() async {
        harness.hears?.call();
        await harness.settle();
      }

      test('only keeps the sound until it is begun', () async {
        await hear();
        expect(now().stage, const LiveSpeechStage.kept());
        expect(now().text.isEmpty, isTrue);
      });

      test('writes down what was said before it was begun', () async {
        await hear();
        listening.begin();
        await harness.settle();
        await write();
        listening.end();
        await harness.settle();
        expect(now().stage, const LiveSpeechStage.done());
        expect(now().text.isEmpty, isFalse);
        expect(now().text.isProvisional, isFalse);
        if (!now().text.isTimed) return;
        var before = Duration.zero;
        for (final word in now().text.words) {
          expect(word.start, greaterThanOrEqualTo(before));
          expect(word.end, greaterThanOrEqualTo(word.start));
          before = word.start;
        }
      });

      test('a committed word stays', () async {
        listening.begin();
        await hear();
        await write();
        listening.end();
        await harness.settle();
        List<String> committed(LiveSpeech speech) => [
          for (final word in speech.text.words.takeWhile(
            (word) => !word.isProvisional,
          ))
            word.text,
        ];
        for (var i = 1; i < told.length; i++) {
          final before = committed(told[i - 1]);
          expect(committed(told[i]).take(before.length), before);
        }
      });

      test('a pause commits what was said', () async {
        listening.begin();
        await hear();
        await write();
        listening.pause();
        await harness.settle();
        expect(now().text.isEmpty, isFalse);
        expect(now().text.isProvisional, isFalse);
        expect(now().stage.isOver, isFalse);
      });

      test('a model that comes after the end still hears all', () async {
        final RecordRecogniserHarness(:holdModel, :releaseModel) = harness;
        if (holdModel == null || releaseModel == null) {
          return markTestSkipped('cannot keep a model away');
        }
        holdModel();
        listen();
        listening.begin();
        await hear();
        listening.end();
        await harness.settle();
        expect(
          now().stage,
          anyOf(
            isA<LiveSpeechStage$Downloading>(),
            isA<LiveSpeechStage$Loading>(),
          ),
        );
        releaseModel();
        await harness.settle();
        expect(now().stage, const LiveSpeechStage.done());
        expect(now().text.isEmpty, isFalse);
      });

      test('a model that has to be asked for waits for that', () async {
        final RecordRecogniserHarness(:withholdModel, :releaseModel) = harness;
        if (withholdModel == null || releaseModel == null) {
          return markTestSkipped('cannot withhold a model');
        }
        withholdModel();
        listen();
        listening.begin();
        await hear();
        expect(now().stage, LiveSpeechStage.needsModel(harness.language));
        listening.pickLanguage(harness.language);
        await harness.settle();
        expect(
          now().stage,
          anyOf(
            isA<LiveSpeechStage$Downloading>(),
            isA<LiveSpeechStage$Loading>(),
          ),
        );
        releaseModel();
        await harness.settle();
        listening.end();
        await harness.settle();
        expect(now().stage, const LiveSpeechStage.done());
        expect(now().text.isEmpty, isFalse);
      });

      test('a model nobody asked for is why it fails', () async {
        final withholdModel = harness.withholdModel;
        if (withholdModel == null) {
          return markTestSkipped('cannot withhold a model');
        }
        withholdModel();
        listen();
        listening.begin();
        await hear();
        listening.end();
        await harness.settle();
        expect(
          now().stage,
          LiveSpeechStage.failed(
            SpeechFailure.noModel(language: harness.language),
          ),
        );
      });

      test('one may end while the next begins', () async {
        listening.begin();
        await hear();
        await write();
        final first = listening..end();
        listen();
        listening.begin();
        await hear();
        await write();
        listening.end();
        await harness.settle();
        for (final one in [first, listening]) {
          expect(one.speech.value.stage, const LiveSpeechStage.done());
          expect(one.speech.value.text.isEmpty, isFalse);
        }
      });

      test('a picked language is told, and given back', () async {
        listening.begin();
        await hear();
        listening.pickLanguage(harness.language);
        await harness.settle();
        expect(now().isLanguagePicked, isTrue);
        expect(now().language, harness.language);
        listening.pickLanguage(null);
        await harness.settle();
        expect(now().isLanguagePicked, isFalse);
      });

      test('one that fails says why and keeps its text', () async {
        final breakDown = harness.breakDown;
        if (breakDown == null) return markTestSkipped('cannot be broken');
        listening.begin();
        await hear();
        await write();
        final before = now().text;
        breakDown();
        await harness.settle();
        expect(now().stage, isA<LiveSpeechStage$Failed>());
        expect(now().text, before.committed);
      });

      test('over or let go, nothing changes any more', () async {
        void everything() => listening
          ..begin()
          ..hear(harness.speech.first)
          ..pause()
          ..pickLanguage(harness.language)
          ..end()
          ..letGo();

        listening.begin();
        await hear();
        listening.end();
        await harness.settle();
        final last = now();
        everything();
        await harness.settle();
        expect(now(), last);

        listen();
        listening.begin();
        await hear();
        listening.letGo();
        final count = told.length;
        everything();
        await write();
        expect(told, hasLength(count));
      });
    });
  }
}
