import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/tinyasr.dart';

import 'speech_files.dart';

/// The files a suite over real models needs; each is opened once.
abstract interface class SpeechFixtures {
  /// Why there are no models, or null when there are. Asked within a test: a
  /// page cannot tell before its tests run.
  Future<String?> get missing;

  /// A model of this name: `en-ru-uk.tzf`, `silero_vad.onnx`, `tinylid.bin` or
  /// `tinypar.tpar`.
  Future<TinyasrModelData> model(String name);

  /// The samples of [speech].
  Future<Float32List> speech(SpeechFile speech);
}

/// What holds for the real library wherever it runs, as opposed to the fake
/// one.
abstract final class LibrarySuite {
  /// What needs no model: refusals, and that nothing ends the process.
  static void withoutModels(Future<TinyasrLibrary> Function() open) {
    group('without models', () {
      late TinyasrLibrary library;
      setUpAll(() async => library = await open());

      test('it tells its version', () => expect(library.version, 10));

      for (final (name, bytes) in [
        ('nothing', Uint8List(0)),
        ('zeros', Uint8List(1000)),
        ('a name and no more', Uint8List.fromList('TZF7'.codeUnits)),
      ]) {
        test('a model of $name is refused with the reason', () {
          expect(
            () => library.loadModels(
              recognizer: TinyasrModelData.bytes(bytes),
              voiceDetector: TinyasrModelData.bytes(Uint8List(10)),
            ),
            throwsA(
              isA<TinyasrException>()
                  .having((e) => e.fault, 'fault', TinyasrFault.recognizer)
                  .having((e) => e.message, 'message', isNotEmpty),
            ),
          );
          expect(
            () => library.loadIdentifier(TinyasrModelData.bytes(bytes)),
            throwsA(
              isA<TinyasrException>().having(
                (e) => e.fault,
                'fault',
                TinyasrFault.identifier,
              ),
            ),
          );
        });
      }

      test('a file that is not there is refused', () {
        const nowhere = TinyasrModelData.file('/nowhere/ru.tzf');
        expect(
          () => library.loadModels(recognizer: nowhere, voiceDetector: nowhere),
          throwsA(isA<TinyasrException>()),
        );
        expect(
          () => library.loadIdentifier(nowhere),
          throwsA(isA<TinyasrException>()),
        );
      });
    });
  }

  /// What needs the models; skipped without them.
  static void withModels(
    Future<TinyasrLibrary> Function() open,
    SpeechFixtures fixtures,
  ) {
    group('with models', () {
      String? missing;

      late TinyasrLibrary library;
      late TinyasrModels models;
      late TinylidModel identifier;
      late Map<SpeechFile, Float32List> speech;

      setUpAll(() async {
        missing = await fixtures.missing;
        if (missing != null) return;
        library = await open();
        speech = {
          for (final file in SpeechFile.values)
            file: await fixtures.speech(file),
        };
        final voiceDetector = await fixtures.model('silero_vad.onnx');
        models = library.loadModels(
          recognizer: await fixtures.model('en-ru-uk.tzf'),
          voiceDetector: voiceDetector,
        );
        identifier = library.loadIdentifier(await fixtures.model('tinylid.bin'))
          ..setVoiceDetector(voiceDetector);
      });
      tearDownAll(() {
        if (missing != null) return;
        models.close();
        identifier.close();
      });

      void modelTest(String name, FutureOr<void> Function() body) =>
          test(name, () async {
            if (missing case final reason?) return markTestSkipped(reason);
            await body();
          });

      String live(Float32List samples, {int beam = 0}) {
        final session = models.startSession(language: 'ru', beam: beam);
        final words = <TinyasrWord>[];
        for (var at = 0; at < samples.length; at += 1600) {
          words.addAll(
            _committed(
              session.push(
                Float32List.sublistView(
                  samples,
                  at,
                  (at + 1600).clamp(0, samples.length),
                ),
              ),
            ),
          );
        }
        words.addAll(_committed(session.finish()));
        expect(session.finish(), isEmpty);
        session.close();
        return TinyasrWord.textOf(words);
      }

      String whole(Float32List samples, {int beam = 0, int threads = 1}) {
        models.setThreads(threads);
        final file = models.startFile(language: 'ru', beam: beam);
        final words = <TinyasrWord>[];
        for (var at = 0; at < samples.length; at += 16000) {
          file.push(
            Float32List.sublistView(
              samples,
              at,
              (at + 16000).clamp(0, samples.length),
            ),
          );
          words.addAll(_ready(file));
        }
        file.finish();
        words.addAll(_ready(file));
        file.close();
        return TinyasrWord.textOf(words);
      }

      modelTest('the file names its languages', () {
        expect(models.languages, ['en', 'ru', 'uk']);
        expect(models.chunk, const Duration(milliseconds: 320));
      });

      for (final file in SpeechFile.values) {
        modelTest('"${file.word}" comes back live and as a file', () {
          expect(live(speech[file]!), contains(file.word));
          expect(whole(speech[file]!), contains(file.word));
        });

        // The model loses a word at the very start of a sound more easily; a
        // quarter of a second before it is enough at any beam.
        modelTest('"${file.word}" comes back after a pause, beam 1', () {
          final samples = Float32List(4000 + speech[file]!.length)
            ..setAll(4000, speech[file]!);
          expect(live(samples, beam: 1), contains(file.word));
          expect(whole(samples, beam: 1), contains(file.word));
        });
      }

      modelTest('the text is the same on any number of threads', () {
        final samples = speech[SpeechFile.twoSentences]!;
        final one = whole(samples);
        expect(whole(samples, threads: 3), one);
        models.setThreads(1);
      });

      modelTest('a session and a file alternate on the same models', () {
        final samples = speech[SpeechFile.privet]!;
        final session = models.startSession(language: 'ru');
        final file = models.startFile(language: 'ru');
        expect(session.language, 'ru');
        expect(file.language, 'ru');
        final said = _committed(session.push(samples));
        file
          ..push(samples)
          ..finish();
        final heard = file.next()!;
        said.addAll(_committed(session.finish()));
        session.close();
        file.close();
        expect(TinyasrWord.textOf(said), contains('Привет'));
        expect(TinyasrWord.textOf(heard), contains('Привет'));
      });

      modelTest('a language it lacks is refused with the ones it has', () {
        for (final language in ['de', '', 'en,ru', 'en-US']) {
          expect(
            () => models.startSession(language: language),
            throwsA(
              isA<TinyasrException>()
                  .having((e) => e.fault, 'fault', TinyasrFault.language)
                  .having((e) => e.message, 'message', contains('en, ru, uk')),
            ),
          );
          expect(
            () => models.startFile(language: language),
            throwsA(isA<TinyasrException>()),
          );
        }
      });

      modelTest('a session asks the clock it was given', () {
        var asked = 0;
        final session = models.startSession(
          language: 'ru',
          clock: () => ++asked / 1000,
        )..push(speech[SpeechFile.da]!);
        expect(asked, isPositive);
        session.close();
      });

      modelTest('a run without sound ends with nothing', () {
        final session = models.startSession(language: 'ru')
          ..setContext(const TinyasrContext(title: 'Анна Каренина'))
          ..push(Float32List(0));
        expect(_committed(session.finish()), isEmpty);
        session.close();
        final file = models.startFile(language: 'ru')
          ..setContext(const TinyasrContext(caption: 'Анна Каренина'))
          ..finish();
        expect(file.next(), isNull);
        expect(file.progress, 1);
        file.close();
      });

      modelTest('the loudest sound there can be breaks nothing', () {
        final loud = Float32List.fromList([
          for (var i = 0; i < 32000; i++) i.isEven ? 3e38 : -3e38,
        ]);
        live(loud);
        whole(loud);
        identifier.detect(loud);
      });

      modelTest('a paragraph model is set and taken away', () async {
        models.setParagraphs(await fixtures.model('tinypar.tpar'));
        expect(whole(speech[SpeechFile.twoSentences]!), contains('документы'));
        models.setParagraphs(null);
        expect(
          () => models.setParagraphs(TinyasrModelData.bytes(Uint8List(99))),
          throwsA(
            isA<TinyasrException>().having(
              (e) => e.fault,
              'fault',
              TinyasrFault.paragraphs,
            ),
          ),
        );
      });

      modelTest('the identifier hears the language', () {
        final samples = speech[SpeechFile.twoSentences]!;
        final found = identifier.detect(
          samples,
          candidates: ['en', 'ru', 'uz-Cyrl'],
        )!;
        expect(found.language, 'ru');
        expect(found.probability, greaterThan(.6));
        expect(identifier.detect(Float32List(32000)), isNull);

        final spoken = identifier.speech(samples);
        expect(spoken.length, inInclusiveRange(16000, samples.length));
        final all = identifier.predict(spoken);
        expect(all.reduce((a, b) => a + b), closeTo(1, .01));
        final some = identifier.restrict(all, ['ru', 'en']);
        final russian = identifier.languages.indexOf('ru');
        expect(some[russian], greaterThanOrEqualTo(all[russian]));
        expect(
          identifier.predict(spoken, parallel: true),
          identifier.predict(spoken),
        );
        // Every third sample is the same sound at a third of the rate.
        expect(
          identifier.predict(spoken, sampleRate: 48000),
          hasLength(identifier.languages.length),
        );
      });

      modelTest('the picture of a sound is as large as it has to be', () {
        final picture = identifier.logMel(speech[SpeechFile.da]!);
        expect(picture, hasLength(80 * 3000));
      });
    });
  }

  /// The words of every piece that is ready.
  static Iterable<TinyasrWord> _ready(TinyasrFile file) sync* {
    for (var piece = file.next(); piece != null; piece = file.next()) {
      yield* piece;
    }
  }

  static List<TinyasrWord> _committed(List<TinyasrTextEvent> events) => [
    for (final event in events)
      if (event case TinyasrCommitted(:final words)) ...words,
  ];
}
