@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';

import '../support/folder_model_source.dart';

/// Live speech with the library and its models, over the synthetic voices of
/// `tinyasr`'s tests. The models are where `TINYASR_TEST_MODELS` says; that
/// package's `tool/fetch_models.dart` downloads them.
void main() {
  final folder = Platform.environment['TINYASR_TEST_MODELS'];
  final skip = folder == null
      ? 'no models: TINYASR_TEST_MODELS names no folder'
      : null;
  // A runner with fewer cores needs longer for the same sound.
  final wait = Duration(seconds: Platform.environment['CI'] == null ? 3 : 8);
  const en = SpokenLanguage('en');
  const ru = SpokenLanguage('ru');

  group('with the library and its models', () {
    late Directory here;
    late SpeechEngine engine;
    late SpeechModelStore models;
    late LastHeardLanguage lastHeard;

    Future<DeviceRecordRecogniser> start({
      LiveSpeechPolicy policy = LiveSpeechPolicy.desktop,
    }) async {
      here = await Directory.systemTemp.createTemp('mpx_speech');
      models = SpeechModelStore(
        storage: SpeechModelStorage(here.path),
        source: FolderModelSource(folder!),
      );
      engine = SpeechEngine(
        // The same effort on every machine.
        policy: SpeechEnginePolicy.desktop.copyWith(smallBelowCores: 0),
        discard: (file) => models.discard(file),
      );
      lastHeard = LastHeardLanguage.inMemory();
      return DeviceRecordRecogniser(
        engine: engine,
        models: models,
        policy: policy,
        lastHeard: lastHeard,
      );
    }

    Future<void> stop() async {
      await engine.dispose();
      models.dispose();
      await here.delete(recursive: true);
    }

    /// Blocks of 20 ms at 48 kHz.
    List<Float32List> blocksOf(Float32List sound) => [
      for (var at = 0; at < sound.length; at += 960)
        sound.sublist(at, math.min(at + 960, sound.length)),
    ];

    Future<List<Float32List>> voice(String name) async {
      final file = await File('../tinyasr/test/files/$name.s16').readAsBytes();
      final data = ByteData.sublistView(file);
      return blocksOf(
        Float32List.fromList([
          for (var at = 0; at + 1 < file.length; at += 2)
            for (var i = 0; i < 3; i++)
              data.getInt16(at, Endian.little) / 32768,
        ]),
      );
    }

    List<Float32List> silence(int seconds) =>
        blocksOf(Float32List(seconds * 48000));

    Future<void> until(
      RecordListening listening,
      bool Function(LiveSpeech speech) test,
    ) async {
      final watch = Stopwatch()..start();
      while (!test(listening.speech.value)) {
        if (watch.elapsed > const Duration(seconds: 120)) {
          fail('It stays at ${listening.speech.value.stage}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    RecordRecogniserContract.run(() async {
      final recogniser = await start();
      return RecordRecogniserHarness(
        recogniser: recogniser,
        speech: await voice('two_sentences'),
        language: ru,
        settle: () => Future.delayed(wait),
        dispose: stop,
      );
    });

    test('another language hears everything from the first word', () async {
      final recogniser = await start();
      addTearDown(stop);
      final listening = recogniser.listen('a', languages: [en, ru])..begin();
      (await voice('two_sentences')).forEach(listening.hear);
      await until(listening, (speech) => speech.language == ru);
      listening.end();
      await until(listening, (speech) => speech.stage.isOver);
      final LiveSpeech(:text, :stage) = listening.speech.value;
      expect(stage, const LiveSpeechStage.done());
      expect(text.text, contains('документы'));
      expect(text.text, isNot(matches(RegExp('[a-zA-Z]'))));
      expect(text.words.first.start, lessThan(const Duration(seconds: 1)));
      expect(lastHeard.language, ru);
    });

    test('words on both sides of a long silence are whole', () async {
      // The engine begins anew every few seconds of it.
      final recogniser = await start(
        policy: LiveSpeechPolicy.desktop.copyWith(
          renewsAfter: () => const Duration(seconds: 5),
        ),
      );
      addTearDown(stop);
      final word = await voice('two_sentences');
      // So that the word falls everywhere in the turn of the engine.
      for (final pause in [4, 5, 6, 7, 23]) {
        final listening = recogniser.listen('a', languages: [ru])
          ..begin()
          ..pickLanguage(ru);
        [...word, ...silence(pause), ...word].forEach(listening.hear);
        listening.end();
        await until(listening, (speech) => speech.stage.isOver);
        final text = listening.speech.value.text;
        expect(
          'документы'.allMatches(text.text),
          hasLength(2),
          reason: '$pause s: $text',
        );
        final half = text.words.length ~/ 2;
        String wordsOf(Iterable<SpokenWord> words) =>
            words.map((word) => word.text.trim()).join(' ');
        expect(
          wordsOf(text.words.skip(half)),
          wordsOf(text.words.take(half)),
          reason: '$pause s',
        );
      }
    });

    /// Hears [sound] in Russian, and gives the longest stretch of it that had
    /// no committed word after it. Fails when a committed word changes.
    Future<Duration> longestOpen(
      DeviceRecordRecogniser recogniser,
      Float32List sound,
    ) async {
      final listening = recogniser.listen('a', languages: [ru])
        ..begin()
        ..pickLanguage(ru);
      var longest = Duration.zero;
      var committed = const <SpokenWord>[];
      listening.speech.addListener(() {
        final words = listening.speech.value.text.words;
        final sure = [...words.where((word) => !word.isProvisional)];
        expect(sure.take(committed.length), committed);
        committed = sure;
        if (words.isEmpty) return;
        final open = words.last.end - (sure.lastOrNull?.end ?? Duration.zero);
        if (open > longest) longest = open;
      });
      blocksOf(sound).forEach(listening.hear);
      listening.end();
      await until(listening, (speech) => speech.stage.isOver);
      return longest;
    }

    Float32List joined(List<Float32List> blocks) =>
        Float32List.fromList([for (final block in blocks) ...block]);

    test('speech without pauses stays under the limit by itself', () async {
      final recogniser = await start(
        policy: LiveSpeechPolicy.desktop.copyWith(renewsAfter: () => null),
      );
      addTearDown(stop);
      final loud = [
        for (final block in await voice('two_sentences'))
          if (block.fold<double>(0, (sum, x) => sum + x * x) > .096) block,
      ];
      final sound = joined([for (var i = 0; i < 6; i++) ...loud]);
      expect(
        await longestOpen(recogniser, sound),
        lessThan(LiveSpeechPolicy.desktop.renewsAfter!),
      );
    });

    test('voices all at once are committed in time', () async {
      final recogniser = await start();
      addTearDown(stop);
      final one = joined(await voice('two_sentences'));
      final sound = Float32List.fromList([
        for (var i = 0; i < 40 * 48000; i++)
          [
                for (final (k, speed) in [1, .9, 1.1, .82].indexed)
                  one[((i + k * 70368) * speed).floor() % one.length],
              ].reduce((a, b) => a + b) *
              .3,
      ]);
      expect(
        await longestOpen(recogniser, sound),
        lessThan(
          LiveSpeechPolicy.desktop.renewsAfter! + const Duration(seconds: 2),
        ),
      );
    });
  }, skip: skip);
}
