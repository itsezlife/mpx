import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';
import 'package:tinyasr/tinyasr.dart';

const _en = SpokenLanguage('en');
const _ru = SpokenLanguage('ru');

void main() {
  late FakeSpeechEngine fake;
  late SpeechEngine engine;

  void start({SpeechEnginePolicy policy = const SpeechEnginePolicy()}) {
    fake = FakeSpeechEngine(policy: policy);
    engine = fake.engine;
  }

  setUp(start);
  tearDown(() async {
    fake.library.resume();
    await engine.dispose();
    expect(fake.library.loaded, 0);
    expect(fake.library.running, 0);
  });

  Stream<Float32List> seconds(int count) =>
      Stream.fromIterable(List.generate(count, (_) => Float32List(16000)));

  Future<TinyasrRun> clip(SpeechTurn turn, {String model = 'a'}) =>
      turn.hearClip(
        FakeSpeechEngine.filesOf(model),
        language: _en,
        sound: seconds(3),
      );

  Future<String> textOf(TinyasrRun run) async => TinyasrWord.textOf([
    await for (final event in run.events)
      if (event case TinyasrCommitted(:final words)) ...words,
  ]);

  List<String> loads() => [
    for (final call in fake.library.calls)
      if (call == 'free')
        call
      else if (call.startsWith('load_file'))
        call.split(' ')[1].split('/').last,
  ];

  void timed(void Function(FakeAsync time) body) {
    fakeAsync((time) {
      start();
      body(time);
      unawaited(engine.dispose());
      time.flushTimers();
      expect(fake.library.loaded, 0);
    });
    // What began in that time cannot end in another.
    start();
  }

  group('a turn', () {
    test('hears a clip and gives the engine back', () async {
      final turn = engine.turn(SpeechPriority.clip);
      expect(await textOf(await clip(turn)), 'one two three');
      expect(turn.loss, isNull);
      await turn.end();
      expect(turn.loss, SpeechTurnLoss.ended);
      expect(await turn.over, SpeechTurnLoss.ended);
      await turn.end();
    });

    test('of a clip waits for the one before', () async {
      final first = engine.turn(SpeechPriority.clip);
      final second = engine.turn(SpeechPriority.clip);
      await pumpEventQueue();
      var hasBegun = false;
      unawaited(second.begun.then((_) => hasBegun = true));
      await pumpEventQueue();
      expect(hasBegun, isFalse);
      await first.end();
      await pumpEventQueue();
      expect(hasBegun, isTrue);
    });

    test('that is ended while it waits never begins to work', () async {
      engine.turn(SpeechPriority.clip);
      final second = engine.turn(SpeechPriority.clip);
      final hearing = clip(second);
      unawaited(second.end());
      await expectLater(
        hearing,
        throwsA(
          isA<SpeechTurnLost>().having(
            (lost) => lost.loss,
            'loss',
            SpeechTurnLoss.ended,
          ),
        ),
      );
    });

    test('ends what it hears', () async {
      final turn = engine.turn(SpeechPriority.live);
      final run = await turn.hearLive(
        FakeSpeechEngine.filesOf('a'),
        language: _en,
      );
      run.add(Float32List(16000));
      await turn.end();
      expect(fake.library.running, 0);
      expect(
        await run.events.toList(),
        everyElement(isNot(isA<TinyasrDone>())),
      );
    });

    test('has the effort and the context of the policy', () async {
      await engine.dispose();
      start(policy: SpeechEnginePolicy.web.copyWith(longestContext: 5));
      final turn = engine.turn(SpeechPriority.live);
      await turn.hearLive(
        FakeSpeechEngine.filesOf('a'),
        language: _ru,
        context: const SpeechContext(title: 'Anna Lee'),
      );
      await pumpEventQueue();
      expect(fake.setups.single.threads, 1);
      expect(
        fake.setups.single.effort,
        const SpeechEffort(liveBeam: 4, clipBeam: 1, isLowCpu: true),
      );
      expect(
        fake.library.calls,
        contains(allOf(startsWith('session_new'), contains('ru'))),
      );
      expect(
        fake.library.calls,
        contains(allOf(contains('Anna'), isNot(contains('Lee')))),
      );
    });
  });

  group('live speech', () {
    test('takes the turn of a clip, and the clip has the next', () async {
      final heard = engine.turn(SpeechPriority.clip);
      final waiting = engine.turn(SpeechPriority.clip);
      final run = await clip(heard);
      final events = run.events.toList();

      final live = engine.turn(SpeechPriority.live);
      expect(heard.loss, SpeechTurnLoss.gaveWay);
      expect(
        await events,
        everyElement(isNot(anyOf(isA<TinyasrDone>(), isA<TinyasrFailed>()))),
      );
      await live.begun;
      await pumpEventQueue();
      expect(waiting.loss, isNull);

      var hasBegun = false;
      unawaited(waiting.begun.then((_) => hasBegun = true));
      await pumpEventQueue();
      expect(hasBegun, isFalse);
      await live.end();
      await waiting.begun;
      expect(await textOf(await clip(waiting)), 'one two three');
    });

    test('of two at once with one model shares it', () async {
      final texts = <Future<String>>[];
      for (var i = 0; i < 2; i++) {
        final turn = engine.turn(SpeechPriority.live);
        final run = await turn.hearLive(
          FakeSpeechEngine.filesOf('a'),
          language: _en,
        );
        texts.add(textOf(run));
        for (var second = 0; second < 2; second++) {
          run.add(Float32List(16000));
        }
        run.finish();
      }
      expect(await texts.wait, ['one two', 'one two']);
      expect(loads(), ['a']);
    });

    test(
      'with another model waits for the one before, and no longer',
      () async {
        final first = engine.turn(SpeechPriority.live);
        final ending = await first.hearLive(
          FakeSpeechEngine.filesOf('a'),
          language: _en,
        );
        final second = engine.turn(SpeechPriority.live);
        TinyasrLiveRun? started;
        final starting = second
            .hearLive(FakeSpeechEngine.filesOf('b'), language: _en)
            .then((run) => started = run);
        await pumpEventQueue();
        expect(started, isNull);

        // Nothing else of the first is in its way.
        expect(
          await first.identify(FakeSpeechEngine.filesOf('a'), Float32List(8)),
          isNotNull,
        );
        ending
          ..add(Float32List(16000))
          ..finish();
        expect(await textOf(ending), 'one');
        await first.end();
        await starting;
        expect(loads(), ['a', 'free', 'b']);
      },
    );

    test(
      'goes on with its own model while another one is waited for',
      () async {
        final first = engine.turn(SpeechPriority.live);
        await first.hearLive(FakeSpeechEngine.filesOf('a'), language: _en);
        final second = engine.turn(SpeechPriority.live);
        final starting = second.hearLive(
          FakeSpeechEngine.filesOf('b'),
          language: _en,
        );
        await pumpEventQueue();
        await first.hearLive(FakeSpeechEngine.filesOf('a'), language: _ru);
        // Another one is behind it.
        final changing = first.hearLive(
          FakeSpeechEngine.filesOf('c'),
          language: _ru,
        );
        await starting;
        await second.end();
        await changing;
        expect(loads(), ['a', 'free', 'b', 'free', 'c']);
      },
    );

    test('that is over does not keep the next one waiting', () async {
      final first = engine.turn(SpeechPriority.live);
      await first.hearLive(FakeSpeechEngine.filesOf('a'), language: _en);
      final gone = engine.turn(SpeechPriority.live);
      final never = gone.hearLive(FakeSpeechEngine.filesOf('b'), language: _en);
      final failed = expectLater(never, throwsA(isA<SpeechTurnLost>()));
      await pumpEventQueue();
      await gone.end();
      await failed;
      await first.hearLive(FakeSpeechEngine.filesOf('c'), language: _en);
      expect(loads(), ['a', 'free', 'c']);
    });
  });

  group('the language', () {
    test('is told in shares, and the identifier is loaded once', () async {
      fake.library.shares = {
        'en': .125,
        'ru': .5,
        'other': .25,
        'nospeech': .125,
      };
      final turn = engine.turn(SpeechPriority.clip);
      final files = FakeSpeechEngine.filesOf('a');
      expect(
        await turn.identify(files, Float32List(8)),
        LanguageShares({_en: .125, _ru: .5}, other: .25, noSpeech: .125),
      );
      await clip(turn, model: 'b');
      await turn.identify(files, Float32List(8), candidates: [_ru]);
      expect(
        fake.library.calls.where((call) => call.startsWith('lid_load')),
        hasLength(1),
      );
      expect(fake.library.calls.last, 'lid_restrict ru');
    });

    test('is not told without an identifier or a candidate', () async {
      final turn = engine.turn(SpeechPriority.clip);
      expect(
        await turn.identify(
          FakeSpeechEngine.filesOf('a', hasIdentifier: false),
          Float32List(8),
        ),
        isNull,
      );
      expect(
        await turn.identify(
          FakeSpeechEngine.filesOf('a'),
          Float32List(8),
          candidates: [],
        ),
        isNull,
      );
      fake.library.refusal = 'no identifier';
      expect(
        await turn.identify(FakeSpeechEngine.filesOf('a'), Float32List(8)),
        isNull,
      );
      expect(fake.discarded, [FakeSpeechEngine.fileOf('identifier')]);
    });
  });

  group('a file that does not load', () {
    Matcher blames(TinyasrFault fault) =>
        throwsA(isA<TinyasrException>().having((e) => e.fault, 'fault', fault));

    test('is discarded: the recogniser', () async {
      fake.library.refusal = 'not a model';
      final turn = engine.turn(SpeechPriority.clip);
      await expectLater(clip(turn), blames(TinyasrFault.recognizer));
      expect(fake.discarded, [FakeSpeechEngine.fileOf('a')]);
      expect(turn.loss, isNull);
      await clip(turn);
    });

    test('is discarded: the detector', () async {
      fake.library.refusal = 'no VAD model';
      final turn = engine.turn(SpeechPriority.clip);
      await expectLater(clip(turn), blames(TinyasrFault.voiceDetector));
      expect(fake.discarded, [FakeSpeechEngine.fileOf('detector')]);
    });

    test('is done without: the paragraph model', () async {
      fake.library.refusedFiles.add('/models/paragraphs');
      final turn = engine.turn(SpeechPriority.clip);
      final run = await turn.hearClip(
        FakeSpeechEngine.filesOf('a', hasParagraphs: true),
        language: _en,
        sound: seconds(1),
      );
      expect(await textOf(run), 'one');
      expect(fake.discarded, [FakeSpeechEngine.fileOf('paragraphs')]);
    });

    test('is discarded when it cannot be read', () async {
      final gone = SpeechModelData(
        sha256: const SpeechFileHash('gone'),
        read: () async => throw StateError('deleted'),
      );
      final turn = engine.turn(SpeechPriority.clip);
      await expectLater(
        turn.hearClip(
          SpeechModelSet(
            recogniser: gone,
            detector: FakeSpeechEngine.fileOf('detector'),
          ),
          language: _en,
          sound: seconds(1),
        ),
        blames(TinyasrFault.recognizer),
      );
      expect(fake.discarded, [gone]);
    });
  });

  group('the memory', () {
    test('is given back a minute after the last use', () {
      timed((time) {
        final turn = engine.turn(SpeechPriority.clip);
        unawaited(clip(turn));
        time.elapse(const Duration(minutes: 5));
        expect(fake.library.loaded, 1);
        unawaited(turn.end());
        time.elapse(const Duration(seconds: 59));
        expect(fake.library.loaded, 1);
        time.elapse(const Duration(seconds: 2));
        expect(fake.library.loaded, 0);

        // The next use loads again.
        unawaited(clip(engine.turn(SpeechPriority.clip)));
        time.elapse(const Duration(seconds: 1));
        expect(fake.library.loaded, 1);
        expect(fake.setups, hasLength(2));
      });
    });

    test('counts from the last of several uses', () {
      timed((time) {
        final files = FakeSpeechEngine.filesOf('a');
        unawaited(engine.warm(files));
        time.elapse(const Duration(seconds: 40));
        unawaited(engine.turn(SpeechPriority.clip).end());
        time.elapse(const Duration(seconds: 40));
        expect(fake.library.loaded, 1);
        time.elapse(const Duration(seconds: 30));
        expect(fake.library.loaded, 0);
      });
    });

    test('is given back at once on a warning', () async {
      final turn = engine.turn(SpeechPriority.clip);
      await clip(turn);
      await turn.end();
      expect(fake.library.loaded, 1);
      fake.warnOfMemory();
      await pumpEventQueue();
      expect(fake.library.loaded, 0);
    });

    test(
      'a warning ends the clip that is heard, and the next goes on',
      () async {
        final heard = engine.turn(SpeechPriority.clip);
        await clip(heard);
        final next = engine.turn(SpeechPriority.clip);
        fake.warnOfMemory();
        expect(heard.loss, SpeechTurnLoss.memory);
        expect(await textOf(await clip(next)), 'one two three');
        expect(fake.setups, hasLength(2));
      },
    );

    test('a warning leaves live speech alone until it ends', () async {
      final turn = engine.turn(SpeechPriority.live);
      final run = await turn.hearLive(
        FakeSpeechEngine.filesOf('a'),
        language: _en,
      );
      fake.warnOfMemory();
      run
        ..add(Float32List(16000))
        ..finish();
      expect(await textOf(run), 'one');
      expect(turn.loss, isNull);
      expect(fake.library.loaded, 1);
      await turn.end();
      await pumpEventQueue();
      expect(fake.library.loaded, 0);
    });

    test('a warning means nothing where the policy says so', () async {
      await engine.dispose();
      start(policy: const SpeechEnginePolicy(unloadsOnMemoryWarning: false));
      final turn = engine.turn(SpeechPriority.clip);
      await clip(turn);
      fake.warnOfMemory();
      await pumpEventQueue();
      expect(turn.loss, isNull);
      expect(fake.library.loaded, 1);
    });

    test('has a model ahead of the speech', () async {
      await engine.warm(FakeSpeechEngine.filesOf('a'));
      expect(fake.library.loaded, 1);
      final turn = engine.turn(SpeechPriority.live);
      await turn.hearLive(FakeSpeechEngine.filesOf('a'), language: _en);
      expect(loads(), ['a']);
      // And none that is in somebody's way.
      await engine.warm(FakeSpeechEngine.filesOf('b'));
      expect(loads(), ['a']);
    });

    test('takes a paragraph model that came later, between two uses', () async {
      final turn = engine.turn(SpeechPriority.clip);
      await clip(turn);
      await turn.end();
      final next = engine.turn(SpeechPriority.clip);
      await next.hearClip(
        FakeSpeechEngine.filesOf('a', hasParagraphs: true),
        language: _en,
        sound: seconds(1),
      );
      expect(loads(), ['a', 'free', 'a']);
      expect(fake.library.calls, contains('set_para_file /models/paragraphs'));
    });
  });

  group('a hot device', () {
    test('keeps clips waiting until it cools, and live speech not', () async {
      fake.isHot.value = true;
      final waiting = engine.turn(SpeechPriority.clip);
      var hasBegun = false;
      unawaited(waiting.begun.then((_) => hasBegun = true));
      final live = engine.turn(SpeechPriority.live);
      await live.begun;
      await live.end();
      await pumpEventQueue();
      expect(hasBegun, isFalse);
      fake.isHot.value = false;
      await pumpEventQueue();
      expect(hasBegun, isTrue);
    });

    test('lets the clip that is heard go on', () async {
      final turn = engine.turn(SpeechPriority.clip);
      final run = await clip(turn);
      fake.isHot.value = true;
      expect(await textOf(run), 'one two three');
    });

    test('hears clips where the policy says so', () async {
      await engine.dispose();
      start(policy: const SpeechEnginePolicy(clipsWaitForHeat: false));
      fake.isHot.value = true;
      await engine.turn(SpeechPriority.clip).begun;
    });
  });

  group('an engine that breaks down', () {
    test('ends every turn on it, and the next has a new one', () async {
      final turns = [
        engine.turn(SpeechPriority.live),
        engine.turn(SpeechPriority.live),
      ];
      final run = await turns.first.hearLive(
        FakeSpeechEngine.filesOf('a'),
        language: _en,
      );
      fake.library.breakDown();
      run.add(Float32List(16000));
      expect(
        await run.events.toList(),
        everyElement(isNot(anyOf(isA<TinyasrDone>(), isA<TinyasrFailed>()))),
      );
      expect(turns.map((turn) => turn.loss), [
        SpeechTurnLoss.crashed,
        SpeechTurnLoss.crashed,
      ]);

      final turn = engine.turn(SpeechPriority.clip);
      expect(await textOf(await clip(turn)), 'one two three');
      expect(fake.setups, hasLength(2));
    });

    test('while it loads or identifies says so to who waits', () async {
      for (final ask in <Future<Object?> Function(SpeechTurn)>[
        clip,
        (turn) => turn.identify(FakeSpeechEngine.filesOf('a'), Float32List(8)),
      ]) {
        final turn = engine.turn(SpeechPriority.clip);
        fake.library.breakDown();
        await expectLater(
          ask(turn),
          throwsA(
            isA<SpeechTurnLost>().having(
              (lost) => lost.loss,
              'loss',
              SpeechTurnLoss.crashed,
            ),
          ),
        );
      }
    });
  });

  group('without a library', () {
    Future<void> expectNoLibrary() async {
      final turn = engine.turn(SpeechPriority.clip);
      await expectLater(
        clip(turn),
        throwsA(
          isA<TinyasrException>().having(
            (e) => e.fault,
            'fault',
            TinyasrFault.library,
          ),
        ),
      );
      await turn.end();
    }

    test('says so, and starts nothing again', () async {
      fake.library.isAvailable = false;
      expect(engine.availability.value, isNull);
      expect(await engine.checkAvailability(), isA<TinyasrUnavailable>());
      expect(engine.availability.value, isA<TinyasrUnavailable>());
      expect(await engine.version(), 0);
      await expectNoLibrary();
      expect(fake.setups, hasLength(1));
    });

    test('that is there, the next use tries again, but not at once', () {
      timed((time) {
        final told = <TinyasrAvailability?>[];
        engine.availability.addListener(
          () => told.add(engine.availability.value),
        );
        fake.library.starts = false;
        Object? error;
        unawaited(
          engine.version().then<void>(
            (_) {},
            onError: (Object reason) => error = reason,
          ),
        );
        time.elapse(Duration.zero);
        expect(
          engine.availability.value,
          isA<TinyasrUnavailable>().having(
            (answer) => answer.mayOpenLater,
            'mayOpenLater',
            isTrue,
          ),
        );
        expect(error, isA<TinyasrException>());

        // A loop of uses starts it no more often than the policy says.
        final again = engine.policy.opensAgainAfter;
        for (var i = 0; i < 20; i++) {
          unawaited(expectNoLibrary());
          time.elapse(again ~/ 10);
        }
        expect(fake.setups.length, inInclusiveRange(2, 3));

        fake.library.starts = true;
        time.elapse(again);
        int? version;
        unawaited(engine.version().then((found) => version = found));
        time.elapse(Duration.zero);
        expect(version, greaterThan(0));
        expect(told.last, isA<TinyasrAvailable>());
      });
    });

    test('because something else broke, the next use tries again', () async {
      await engine.dispose();
      var isBroken = true;
      engine = SpeechEngine(
        policy: const SpeechEnginePolicy(opensAgainAfter: Duration.zero),
        processor: const SpeechProcessor(),
        discard: (_) async {},
        open: (_) => isBroken
            ? throw StateError('no more threads')
            : fake.library.recognizer(),
      );
      expect(
        await engine.checkAvailability(),
        isA<TinyasrUnavailable>().having(
          (answer) => answer.mayOpenLater,
          'mayOpenLater',
          isTrue,
        ),
      );
      isBroken = false;
      await Future<void>.delayed(Duration.zero);
      expect(await engine.checkAvailability(), isA<TinyasrAvailable>());
    });
  });

  test('disposed, it ends what runs and takes nothing', () async {
    final turn = engine.turn(SpeechPriority.clip);
    await clip(turn);
    final waiting = engine.turn(SpeechPriority.clip);
    await engine.dispose();
    await engine.dispose();
    expect(turn.loss, SpeechTurnLoss.ended);
    expect(waiting.loss, SpeechTurnLoss.ended);
    expect(() => engine.turn(SpeechPriority.live), throwsStateError);
    expect(fake.library.loaded, 0);
  });
}
