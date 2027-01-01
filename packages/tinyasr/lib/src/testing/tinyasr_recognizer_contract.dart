import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tinyasr/src/library/tinyasr_availability.dart';
import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_word.dart';
import 'package:tinyasr/src/recognizer/tinyasr_recognizer.dart';

/// What a [TinyasrRecognizerContract] needs of an implementation.
abstract interface class TinyasrRecognizerHarness {
  /// Creates a recogniser with an available library; the suite closes it.
  TinyasrRecognizer create();

  /// A recognizer's model that hears [language].
  TinyasrModelData get recognizer;

  /// The voice detector's model.
  TinyasrModelData get voiceDetector;

  /// The language identifier's model.
  TinyasrModelData get identifier;

  /// A file that is refused as a recognizer.
  TinyasrModelData get refused;

  /// A language of the model, in which [speech] is.
  String get language;

  /// Some seconds of speech, the first of them in its first second.
  Float32List get speech;
}

/// The behaviour every [TinyasrRecognizer] has.
abstract final class TinyasrRecognizerContract {
  /// Runs the suite over what [create] gives for each test. A test is skipped
  /// with the reason [skip] gives.
  static void run(
    Future<TinyasrRecognizerHarness> Function() create, {
    Future<String?> Function()? skip,
  }) => group('TinyasrRecognizer', () {
    void check(String name, Future<void> Function(_Case t) body) =>
        test(name, () async {
          if (await skip?.call() case final reason?) {
            return markTestSkipped(reason);
          }
          final harness = await create();
          final recognizer = harness.create();
          addTearDown(recognizer.close);
          await body(_Case(harness, recognizer));
        });

    check('tells that the library is there', (t) async {
      expect(await t.recognizer.availability(), isA<TinyasrAvailable>());
    });

    check('hears live sound to its end', (t) async {
      final models = await t.load();
      expect(models.languages, contains(t.harness.language));
      expect(models.chunk, greaterThan(Duration.zero));
      final run = t.live(models);
      t.addSpeech(run);
      run.finish();
      final events = await run.events.toList();
      expect(events.last, isA<TinyasrDone>());
      expect(_textOf(events), isNotEmpty);
      _expectProgress(events, t.harness.speech.length);
      expect(() => run.add(Float32List(1)), returnsNormally);
    });

    check('hears a recording to its end', (t) async {
      final run = t.file(await t.load());
      final events = await run.events.toList();
      expect(events.last, isA<TinyasrDone>());
      expect(_textOf(events), isNotEmpty);
      _expectProgress(events, t.harness.speech.length);
      await run.cancel();
    });

    check('hears recordings one after another, in their order', (t) async {
      final models = await t.load();
      final order = <String>[];
      Stream<Float32List> sound(String name) async* {
        order.add('$name begins');
        yield t.harness.speech;
      }

      await Future.wait([
        for (final name in ['first', 'second', 'third'])
          models
              .startFile(language: t.harness.language, sound: sound(name))
              .events
              .last
              .then((_) => order.add('$name ends')),
      ]);
      expect(order, [
        'first begins',
        'first ends',
        'second begins',
        'second ends',
        'third begins',
        'third ends',
      ]);
    });

    check('hears live sound while a recording is heard', (t) async {
      final models = await t.load();
      var isFileDone = false;
      final file = t.file(models, times: 10);
      final begun = Completer<void>();
      final fileEvents = file.events
          .map((event) {
            if (!begun.isCompleted) begun.complete();
            return event;
          })
          .toList()
          .whenComplete(() => isFileDone = true);
      await begun.future;
      final live = t.live(models);
      t.addSpeech(live);
      live.finish();
      expect((await live.events.toList()).last, isA<TinyasrDone>());
      expect(isFileDone, isFalse);
      expect((await fileEvents).last, isA<TinyasrDone>());
    });

    check('lets go of a recording that is cancelled', (t) async {
      final models = await t.load();
      var heard = 0;
      final run = t.file(models, times: 200, onChunk: () => heard++);
      final next = t.file(models);
      final events = <TinyasrEvent>[];
      final closed = run.events.listen(events.add).asFuture<void>();
      while (events.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      final cancelling = run.cancel();
      final told = events.length;
      await cancelling;
      await closed;
      expect(events, hasLength(told));
      expect(events.last, isNot(isA<TinyasrDone>()));
      // Nobody decodes what nobody hears.
      expect(heard, lessThan(200));
      expect((await next.events.toList()).last, isA<TinyasrDone>());
      await run.cancel();
    });

    check('lets go of live sound that is cancelled', (t) async {
      final run = t.live(await t.load());
      t.addSpeech(run);
      await run.cancel();
      expect(
        await run.events.toList(),
        everyElement(isNot(isA<TinyasrDone>())),
      );
      run
        ..add(Float32List(1))
        ..finish();
    });

    check('a cancelled recording before its turn is never heard', (t) async {
      final models = await t.load();
      final first = t.file(models);
      var isHeard = false;
      final second = t.file(models, onChunk: () => isHeard = true);
      await second.cancel();
      expect(await second.events.isEmpty, isTrue);
      expect((await first.events.toList()).last, isA<TinyasrDone>());
      expect(isHeard, isFalse);
    });

    check('fails a run in a language the models lack', (t) async {
      final models = await t.load();
      for (final run in [
        models.startLive(language: 'xx'),
        models.startFile(language: 'xx', sound: const Stream.empty()),
      ]) {
        expect(await run.events.toList(), [_failed(TinyasrFault.language)]);
      }
    });

    check('fails a recording whose sound fails', (t) async {
      final models = await t.load();
      for (final sound in [
        Stream<Float32List>.error(const FormatException('no such codec')),
        Stream.value(Float32List.fromList([double.nan])),
      ]) {
        final run = models.startFile(
          language: t.harness.language,
          sound: sound,
        );
        expect(await run.events.toList(), [_failed(TinyasrFault.sound)]);
      }
      expect((await t.file(models).events.toList()).last, isA<TinyasrDone>());
    });

    check('takes no sound that is not numbers, and none after the end', (
      t,
    ) async {
      final run = t.live(await t.load());
      expect(
        () => run.add(Float32List.fromList([double.infinity])),
        throwsArgumentError,
      );
      run.finish();
      expect(() => run.add(Float32List(1)), throwsStateError);
      expect((await run.events.toList()).last, isA<TinyasrDone>());
    });

    check('tells the file it refuses', (t) async {
      await expectLater(
        t.recognizer.loadModels(
          recognizer: t.harness.refused,
          voiceDetector: t.harness.voiceDetector,
        ),
        throwsA(
          isA<TinyasrException>().having(
            (e) => e.fault,
            'fault',
            TinyasrFault.recognizer,
          ),
        ),
      );
      await t.load();
    });

    check('unloads models with their runs', (t) async {
      final models = await t.load();
      final live = t.live(models);
      final file = t.file(models, times: 200);
      await models.unload();
      await models.unload();
      for (final run in [live, file]) {
        expect(
          await run.events.toList(),
          everyElement(isNot(isA<TinyasrDone>())),
        );
        await run.cancel();
      }
      expect(() => t.live(models), throwsStateError);
      final again = t.file(await t.load());
      expect((await again.events.toList()).last, isA<TinyasrDone>());
    });

    check('tells the language that is spoken', (t) async {
      final identifier = await t.recognizer.loadIdentifier(
        model: t.harness.identifier,
        voiceDetector: t.harness.voiceDetector,
      );
      final answer = await identifier.identify(
        t.harness.speech,
        candidates: ['en', t.harness.language],
      );
      expect(answer.language, t.harness.language);
      expect(answer.probability, inInclusiveRange(0, 1));
      expect(answer.speech, greaterThan(Duration.zero));
      await expectLater(
        identifier.identify(t.harness.speech, candidates: []),
        throwsArgumentError,
      );

      final shares = await identifier.sharesOf(t.harness.speech);
      expect(shares.keys, contains('other'));
      expect(shares.values, everyElement(inInclusiveRange(0, 1)));
      expect(shares.values.reduce((a, b) => a + b), closeTo(1, .01));
      expect(
        shares.entries.reduce((a, b) => a.value > b.value ? a : b).key,
        t.harness.language,
      );
      final held = await identifier.sharesOf(
        t.harness.speech,
        candidates: [t.harness.language],
      );
      expect(
        held[t.harness.language],
        greaterThanOrEqualTo(shares[t.harness.language]!),
      );
      await expectLater(
        identifier.sharesOf(t.harness.speech, candidates: []),
        throwsArgumentError,
      );
      await identifier.unload();
      await expectLater(
        identifier.identify(t.harness.speech),
        throwsStateError,
      );
    });

    check('closes with everything that runs', (t) async {
      final models = await t.load();
      final run = t.file(models, times: 200);
      await t.recognizer.close();
      await t.recognizer.close();
      expect(
        await run.events.toList(),
        everyElement(isNot(isA<TinyasrDone>())),
      );
      expect(() => t.live(models), throwsStateError);
      expect(t.load, throwsStateError);
      expect(t.recognizer.availability, throwsStateError);
      await models.unload();
    });

    check('closes unused', (t) => t.recognizer.close());
  });

  static String _textOf(List<TinyasrEvent> events) => TinyasrWord.textOf([
    for (final event in events)
      if (event case TinyasrCommitted(:final words)) ...words,
  ]);

  static Matcher _failed(TinyasrFault fault) =>
      isA<TinyasrFailed>().having((e) => e.reason.fault, 'fault', fault);

  static void _expectProgress(List<TinyasrEvent> events, int samples) {
    final positions = [
      for (final event in events)
        if (event case TinyasrProgress(:final position)) position,
    ];
    expect(positions, isNotEmpty);
    for (var i = 1; i < positions.length; i++) {
      expect(positions[i], greaterThan(positions[i - 1]));
    }
    // A frame of the library is 40 ms, and the last one is filled up.
    expect(positions.last.inMilliseconds, closeTo(samples / 16, 50));
  }
}

final class _Case {
  _Case(this.harness, this.recognizer);

  final TinyasrRecognizerHarness harness;
  final TinyasrRecognizer recognizer;

  Future<TinyasrLoadedModels> load() => recognizer.loadModels(
    recognizer: harness.recognizer,
    voiceDetector: harness.voiceDetector,
  );

  TinyasrLiveRun live(TinyasrLoadedModels models) =>
      models.startLive(language: harness.language);

  /// Adds the speech as a microphone gives it.
  void addSpeech(TinyasrLiveRun run) {
    final speech = harness.speech;
    for (var at = 0; at < speech.length; at += 1600) {
      final end = (at + 1600).clamp(0, speech.length);
      run.add(Float32List.sublistView(speech, at, end));
    }
  }

  /// Starts on the speech [times] over.
  TinyasrRun file(
    TinyasrLoadedModels models, {
    int times = 1,
    void Function()? onChunk,
  }) => models.startFile(
    language: harness.language,
    sound: Stream.fromIterable(Iterable.generate(times, (_) => harness.speech))
        .map((chunk) {
          onChunk?.call();
          return chunk;
        }),
  );
}
