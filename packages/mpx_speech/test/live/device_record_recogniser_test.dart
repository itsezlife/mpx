import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';
import 'package:tinyasr/testing.dart';
import 'package:tinyasr/tinyasr.dart';

import '../support/live_speech_harness.dart';

const _en = LiveSpeechHarness.en;
const _de = LiveSpeechHarness.de;
const _uz = LiveSpeechHarness.uz;

/// A recogniser of a contract's test, whose next listening can lack its model.
final class _OneByOne implements RecordRecogniser {
  _OneByOne(this.here, this.coming, this.withheld);

  final RecordRecogniser here;
  final RecordRecogniser coming;
  final RecordRecogniser withheld;
  late RecordRecogniser next = here;

  late RecordListening last;

  @override
  RecordListening listen(
    Object ownerKey, {
    List<SpokenLanguage> languages = const [],
  }) => last = next.listen(ownerKey, languages: languages);
}

/// Hears, and breaks when an identifier is asked for.
final class _NoIdentifier implements TinyasrRecognizer {
  _NoIdentifier(this._recognizer);

  final TinyasrRecognizer _recognizer;

  @override
  Future<TinyasrAvailability> availability() => _recognizer.availability();

  @override
  Future<TinyasrLoadedModels> loadModels({
    required TinyasrModelData recognizer,
    required TinyasrModelData voiceDetector,
    TinyasrModelData? paragraphs,
  }) => _recognizer.loadModels(
    recognizer: recognizer,
    voiceDetector: voiceDetector,
    paragraphs: paragraphs,
  );

  @override
  Future<TinyasrLoadedIdentifier> loadIdentifier({
    required TinyasrModelData model,
    required TinyasrModelData voiceDetector,
  }) => throw UnimplementedError();

  @override
  Future<void> close() => _recognizer.close();
}

void main() {
  RecordRecogniserContract.run(() async {
    final ready = await LiveSpeechHarness.start(
      limits: const SpeechEnginePolicy(retriesAfterCrash: 0),
    );
    final coming = await LiveSpeechHarness.start(here: {});
    final withheld = await LiveSpeechHarness.start(
      here: {},
      fetches: SpeechFetchPolicy.whenAsked,
    );
    final recogniser = _OneByOne(
      ready.recogniser(),
      coming.recogniser(),
      withheld.recogniser(),
    );
    var isReleased = false;
    return RecordRecogniserHarness(
      recogniser: recogniser,
      speech: LiveSpeechHarness.speech(2),
      holdModel: () => recogniser.next = recogniser.coming,
      withholdModel: () => recogniser.next = recogniser.withheld,
      releaseModel: () => isReleased = true,
      breakDown: () {
        ready.library.breakDown();
        LiveSpeechHarness.speech(1).forEach(recogniser.last.hear);
      },
      settle: () async {
        await LiveSpeechHarness.settle();
        if (!isReleased) return;
        await coming.arrive();
        await withheld.arrive();
      },
    );
  });

  test('begins at once with what was kept, and ends with every word', () async {
    final harness = await LiveSpeechHarness.start();
    final listening = harness.recogniser().listen('a', languages: [_en]);
    await listening.hearAll(LiveSpeechHarness.speech(3));
    expect(harness.library.calls, isNot(contains(startsWith('session'))));
    listening.begin();
    await LiveSpeechHarness.settle();
    listening.end();
    await LiveSpeechHarness.settle();
    expect(listening.words, 'one two three');
    expect(listening.stage, const LiveSpeechStage.done());
  });

  group('another language', () {
    test('is heard from the first sample, over the old text', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.shares = {'en': .05, 'de': 0, 'uz': .95};
      final listening = harness.recogniser().listen('a', languages: [_en, _uz]);
      final texts = <String>[];
      listening.speech.addListener(() => texts.add(listening.words));
      listening.begin();
      await listening.hearAll(LiveSpeechHarness.speech(.9));
      expect(listening.words, isNotEmpty);
      expect(listening.speech.value.language, isNull);
      texts.clear();
      await listening.hearAll(LiveSpeechHarness.speech(2.1));
      expect(listening.speech.value.language, _uz);
      expect(harness.lastHeard.language, _uz);
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.words, 'one two three');
      expect(
        listening.speech.value.text.words.first.start,
        lessThan(const Duration(seconds: 1)),
      );
      expect(texts, everyElement(isNotEmpty));
      expect(listening.stage, const LiveSpeechStage.done());
    });

    test(
      'stays away while its model comes, and the old text with it',
      () async {
        final harness = await LiveSpeechHarness.start(
          here: {'detector', 'identifier', 'shared'},
        );
        harness.library.shares = {'en': .05, 'de': 0, 'uz': .95};
        final listening = harness.recogniser().listen(
          'a',
          languages: [_en, _uz],
        )..begin();
        await listening.hearAll(LiveSpeechHarness.speech(3));
        expect(listening.stage, isA<LiveSpeechStage$Downloading>());
        expect(listening.words, 'one two three');
        listening.end();
        await LiveSpeechHarness.settle();
        expect(listening.stage.isOver, isFalse);
        harness.library.words = ['bir', 'ikki', 'uch'];
        await harness.arrive();
        expect(listening.words, 'bir ikki uch');
        expect(listening.stage, const LiveSpeechStage.done());
      },
    );

    test('that does not arrive leaves the old one writing', () async {
      final harness = await LiveSpeechHarness.start(
        here: {'detector', 'identifier', 'shared'},
      );
      harness.library.shares = {'en': .05, 'de': 0, 'uz': .95};
      final listening = harness.recogniser().listen('a', languages: [_en, _uz])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(2));
      harness.source.fail();
      await LiveSpeechHarness.settle();
      expect(listening.stage, const LiveSpeechStage.listening());
      await listening.hearAll(LiveSpeechHarness.speech(1));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.words, 'one two three');
      expect(listening.stage, const LiveSpeechStage.done());
    });

    test('hears no more than is kept, after what was written', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library
        ..words = []
        ..shares = {'en': .98, 'de': 0, 'uz': .02};
      final listening =
          harness
              .recogniser(
                LiveSpeechPolicy.android.copyWith(
                  kept: () => const Duration(seconds: 3),
                ),
              )
              .listen('a', languages: [_en, _uz])
            ..begin();
      harness.library.tellLive([_committed('early', 0)]);
      await listening.hearAll(LiveSpeechHarness.speech(1));
      for (var i = 0; i < 9; i++) {
        listening.pause();
        await listening.hearAll(LiveSpeechHarness.speech(1));
      }
      harness.library.words = ['late'];
      listening.pickLanguage(_uz);
      await LiveSpeechHarness.settle();
      expect(listening.words, startsWith('early late'));
      expect(
        listening.speech.value.text.words[1].start,
        greaterThan(const Duration(seconds: 5)),
      );
    });

    test('is told also when the list of models is late', () async {
      final harness = await LiveSpeechHarness.start(here: {}, isOffline: true);
      harness.library.shares = {'en': .05, 'de': 0, 'uz': .95};
      harness.source.files = FakeSpeechModelSource.sample;
      final listening = harness.recogniser().listen('a', languages: [_en, _uz])
        ..begin();
      LiveSpeechHarness.speech(1.7).forEach(listening.hear);
      await harness.arrive();
      expect(listening.speech.value.language, _uz);
      expect(listening.words, 'one two');
    });

    test('stays when English follows it in the same model', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.shares = {'en': .02, 'de': .98, 'uz': 0};
      final listening = harness.recogniser().listen('a', languages: [_de, _en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(3));
      expect(listening.speech.value.language, _de);
      final calls = harness.library.calls.length;
      harness.library.shares = {'en': .98, 'de': .02, 'uz': 0};
      await listening.hearAll(LiveSpeechHarness.speech(8));
      expect(harness.library.calls.skip(calls), contains(startsWith('lid')));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.speech.value.language, _de);
      expect(
        harness.library.calls.skip(calls),
        isNot(contains(startsWith('session_new en'))),
      );
      expect(harness.lastHeard.language, _de);
    });

    test('that follows English is heard, also after a long time', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.shares = {'en': .98, 'de': .02, 'uz': 0};
      final listening = harness.recogniser().listen('a', languages: [_en, _de])
        ..begin();
      for (var i = 0; i < 8; i++) {
        await listening.hearAll(LiveSpeechHarness.speech(5));
      }
      expect(listening.speech.value.language, _en);
      harness.library.shares = {'en': .02, 'de': .98, 'uz': 0};
      await listening.hearAll(LiveSpeechHarness.speech(7));
      expect(listening.speech.value.language, _de);
    });

    test('is not told where one alone is chosen', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.shares = {'en': .05, 'de': 0, 'uz': .95};
      harness.store.choose([_en]);
      final listening = harness.recogniser().listen('a', languages: [_uz])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(3));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.speech.value.language, _en);
      expect(harness.library.calls, isNot(contains(startsWith('lid'))));
    });
  });

  group('a picked language', () {
    test('before the text is asked for is what it starts in', () async {
      final harness = await LiveSpeechHarness.start(
        here: {'detector', 'identifier', 'shared'},
        fetches: SpeechFetchPolicy.whenAsked,
      );
      final listening = harness.recogniser().listen('a', languages: [_en, _uz])
        ..pickLanguage(_uz);
      await listening.hearAll(LiveSpeechHarness.speech(1.7));
      expect(harness.source.reads, isEmpty);
      expect(listening.stage, const LiveSpeechStage.kept());
      listening.begin();
      await harness.arrive();
      expect(listening.words, 'one two');
      expect(
        harness.library.calls.where((call) => call.startsWith('session_new')),
        ['session_new uz-Latn'],
      );
    });

    test('nobody writes is not taken', () async {
      final harness = await LiveSpeechHarness.start();
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin()
        ..pickLanguage(const SpokenLanguage('fr'));
      await listening.hearAll(LiveSpeechHarness.speech(1.7));
      expect(listening.speech.value.isLanguagePicked, isFalse);
      expect(listening.words, 'one two');
    });

    for (final (name, ask)
        in <(String, void Function(LiveSpeechHarness, RecordListening))>[
          ('picked', (_, listening) => listening.pickLanguage(_uz)),
          (
            'chosen in the settings',
            (harness, _) => harness.store.choose([_uz]),
          ),
        ]) {
      test('$name while another is written is heard from the start', () async {
        final harness = await LiveSpeechHarness.start();
        final listening = harness.recogniser().listen('a', languages: [_en])
          ..begin();
        await listening.hearAll(LiveSpeechHarness.speech(1.7));
        expect(listening.words, 'one two');
        harness.library.words = ['bir', 'ikki'];
        ask(harness, listening);
        await LiveSpeechHarness.settle();
        expect(listening.words, 'bir ikki');
        expect(listening.speech.value.language, _uz);
      });

      test('$name takes the words of the other away while its model '
          'comes', () async {
        final harness = await LiveSpeechHarness.start(
          here: {'detector', 'identifier', 'shared'},
        );
        final listening = harness.recogniser().listen('a', languages: [_en])
          ..begin();
        await listening.hearAll(LiveSpeechHarness.speech(1.7));
        final texts = <String>{};
        ask(harness, listening);
        await LiveSpeechHarness.settle();
        listening.speech.addListener(() => texts.add(listening.words));
        expect(listening.words, isEmpty);
        expect(listening.stage, isA<LiveSpeechStage$Downloading>());
        harness.library.words = ['bir', 'ikki', 'uch'];
        await listening.hearAll(LiveSpeechHarness.speech(1));
        await harness.arrive();
        expect(listening.words, 'bir ikki uch');
        expect(texts.join(' '), isNot(contains('one')));
      });

      test('$name gives the words back when its model does not come', () async {
        final harness = await LiveSpeechHarness.start(
          here: {'detector', 'identifier', 'shared'},
        );
        final listening = harness.recogniser().listen('a', languages: [_en])
          ..begin();
        await listening.hearAll(LiveSpeechHarness.speech(1.7));
        ask(harness, listening);
        await LiveSpeechHarness.settle();
        harness.source.fail();
        await LiveSpeechHarness.settle();
        expect(listening.words, 'one two');
        expect(listening.stage, const LiveSpeechStage.listening());
      });
    }

    test('is the choice from then on, and so is to have it told', () async {
      final harness = await LiveSpeechHarness.start();
      final listening = harness.recogniser().listen('a', languages: [_en, _uz])
        ..begin()
        ..pickLanguage(_uz);
      await LiveSpeechHarness.settle();
      expect(harness.store.state.value.chosen, [_uz]);
      final next = harness.recogniser().listen('b', languages: [_en])..begin();
      await LiveSpeechHarness.settle();
      expect(next.speech.value.language, _uz);
      expect(next.speech.value.isLanguagePicked, isTrue);
      next.pickLanguage(null);
      expect(harness.store.state.value.chosen, isEmpty);
      expect(next.speech.value.isLanguagePicked, isFalse);
      // The other one takes it as a change of the settings.
      expect(listening.speech.value.isLanguagePicked, isFalse);
    });

    test('is for its text alone where the policy says so', () async {
      final harness = await LiveSpeechHarness.start();
      harness
          .recogniser(LiveSpeechPolicy.android.copyWith(keepsPicked: false))
          .listen('a', languages: [_en])
        ..begin()
        ..pickLanguage(_uz);
      await LiveSpeechHarness.settle();
      expect(harness.store.state.value.chosen, isEmpty);
    });

    test('chosen in the settings is what it writes already', () async {
      final harness = await LiveSpeechHarness.start();
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(1.7));
      final calls = harness.library.calls.length;
      harness.store.choose([_en, _uz]);
      harness.store.choose([_en]);
      await LiveSpeechHarness.settle();
      expect(
        harness.library.calls.skip(calls),
        isNot(contains(startsWith('session_new'))),
      );
      expect(listening.words, 'one two');
    });

    test('is offered with the likely ones first', () async {
      final harness = await LiveSpeechHarness.start();
      final listening = harness.recogniser().listen('a', languages: [_uz, _de]);
      expect(listening.speech.value.languages, [_uz, _de, _en]);
    });
  });

  group('a model that is only fetched when asked for', () {
    const nothing = {'detector', 'identifier'};
    for (final (name, policy, here, chosen, heard, starts) in [
      ('likely', LiveSpeechPolicy.android, nothing, false, false, true),
      ('likely', LiveSpeechPolicy.desktop, nothing, false, false, true),
      ('likely', LiveSpeechPolicy.web, nothing, false, false, true),
      ('likely', LiveSpeechPolicy.ios, nothing, false, false, false),
      ('chosen', LiveSpeechPolicy.ios, nothing, true, false, true),
      ('heard before', LiveSpeechPolicy.ios, nothing, false, true, true),
      (
        'likely and here',
        LiveSpeechPolicy.ios,
        {...nothing, 'own'},
        false,
        false,
        true,
      ),
      (
        'likely, with another here',
        LiveSpeechPolicy.ios,
        {...nothing, 'shared'},
        false,
        false,
        false,
      ),
    ]) {
      final preset = policy.fetchesForLikely ? 'fetches' : 'asks';
      test('$name, $preset: ${starts ? 'starts' : 'waits'}', () async {
        final harness = await LiveSpeechHarness.start(here: here);
        if (chosen) harness.store.choose([_uz]);
        if (heard) harness.lastHeard.language = _uz;
        final listening =
            harness.recogniser(policy).listen('a', languages: [_uz])..begin();
        await LiveSpeechHarness.settle();
        expect(
          listening.stage,
          starts
              ? isNot(isA<LiveSpeechStage$NeedsModel>())
              : const LiveSpeechStage.needsModel(_uz),
        );
        expect(
          harness.source.reading,
          starts && !here.contains('own') ? ['own'] : isEmpty,
        );
        listening.letGo();
      });
    }

    test('is fetched once its language is heard', () async {
      final harness = await LiveSpeechHarness.start(here: nothing);
      harness.library.shares = {'en': .05, 'de': 0, 'uz': .95};
      final listening =
          harness.recogniser(LiveSpeechPolicy.ios).listen('a', languages: [_uz])
            ..begin();
      await LiveSpeechHarness.settle();
      expect(listening.stage, const LiveSpeechStage.needsModel(_uz));
      await listening.hearAll(LiveSpeechHarness.speech(1.7));
      expect(listening.stage, isA<LiveSpeechStage$Downloading>());
      await harness.arrive();
      expect(listening.words, 'one two');
    });

    test('goes on when it comes from the settings', () async {
      final harness = await LiveSpeechHarness.start(here: nothing);
      final listening =
          harness.recogniser(LiveSpeechPolicy.ios).listen('a', languages: [_uz])
            ..begin();
      await LiveSpeechHarness.settle();
      harness.store.download(_uz);
      await listening.hearAll(LiveSpeechHarness.speech(.7));
      await harness.arrive();
      expect(listening.stage, const LiveSpeechStage.listening());
      expect(listening.words, 'one');
    });
  });

  group('a pause', () {
    test('commits, and what comes after it has its own time', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.words = ['word'];
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(2));
      listening.pause();
      await LiveSpeechHarness.settle();
      expect(listening.speech.value.text.isProvisional, isFalse);
      await listening.hearAll(LiveSpeechHarness.speech(1));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.words, 'word word');
      final [first, second] = listening.speech.value.text.words;
      expect(first.start, Duration.zero);
      // The library said 0 s into a run that began at 2 s, less the silence
      // it heard first.
      expect(second.start, const Duration(seconds: 2));
      expect(second.end, const Duration(milliseconds: 2250));
    });

    test('lets another speech have its own model', () async {
      final harness = await LiveSpeechHarness.start();
      final first = harness.recogniser().listen('a', languages: [_en])..begin();
      await first.hearAll(LiveSpeechHarness.speech(.7));
      final second = harness.recogniser().listen('b', languages: [_uz])
        ..begin();
      await second.hearAll(LiveSpeechHarness.speech(.7));
      expect(second.stage, const LiveSpeechStage.loading());
      first.pause();
      await LiveSpeechHarness.settle();
      expect(second.stage, const LiveSpeechStage.listening());
      expect(second.words, 'one');
      second.end();
      await LiveSpeechHarness.settle();
      await first.hearAll(LiveSpeechHarness.speech(.7));
      first.end();
      await LiveSpeechHarness.settle();
      expect(first.words, 'one one');
      expect(first.stage, const LiveSpeechStage.done());
    });
  });

  group('a long silence', () {
    test('has the engine begin anew, and words on both sides', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.words = [];
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      harness.library.tellLive([_committed('before', .5)]);
      await listening.hearAll(LiveSpeechHarness.speech(1));
      for (var i = 0; i < 10; i++) {
        await listening.hearAll(LiveSpeechHarness.silence(10));
      }
      List<String> begun() => [
        ...harness.library.calls.where((call) => call.startsWith('session_n')),
      ];
      expect(begun(), hasLength(inInclusiveRange(9, 10)));
      expect(harness.library.running, 1);
      harness.library.tellLive([_committed('after', .5)]);
      await listening.hearAll(LiveSpeechHarness.speech(1));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.words, 'before after');
      // What was silent is not heard again.
      final calls = harness.library.calls.length;
      final other =
          harness
              .recogniser(
                LiveSpeechPolicy.android.copyWith(renewsAfter: () => null),
              )
              .listen('b', languages: [_en])
            ..begin();
      await other.hearAll(LiveSpeechHarness.silence(100));
      expect(
        harness.library.calls
            .skip(calls)
            .where((call) => call.startsWith('session_n')),
        hasLength(1),
      );
    });

    test('is not heard again in another language', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.words = [];
      final listening = harness.recogniser().listen('a', languages: [_en, _uz])
        ..begin();
      harness.library.tellLive([_committed('before', .5)]);
      await listening.hearAll(LiveSpeechHarness.speech(1));
      await listening.hearAll(LiveSpeechHarness.silence(90));
      await listening.hearAll(LiveSpeechHarness.speech(1));
      final calls = harness.library.calls.length;
      listening.pickLanguage(_uz);
      await LiveSpeechHarness.settle();
      listening.end();
      await LiveSpeechHarness.settle();
      final heard = harness.library.calls
          .skip(calls)
          .where((call) => call.startsWith('session_push'))
          .map((call) => int.parse(call.split(' ').last))
          .fold(0, (sum, count) => sum + count);
      expect(heard / 16000, lessThan(35));
    });
  });

  group('words that are never committed', () {
    final policy = LiveSpeechPolicy.android.copyWith(
      renewsAfter: () => const Duration(seconds: 12),
    );

    test('are after a while, and none that was shown goes', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.words = ['one', 'two', 'three'];
      final listening = harness.recogniser(policy).listen('a', languages: [_en])
        ..begin();
      final texts = <String>[];
      listening.speech.addListener(() => texts.add(listening.words));
      for (var i = 0; i < 20; i++) {
        await listening.hearAll(LiveSpeechHarness.speech(1));
      }
      for (var i = 1; i < texts.length; i++) {
        expect(texts[i], startsWith(texts[i - 1]));
      }
      final words = listening.speech.value.text.words;
      expect(words.take(3).any((word) => word.isProvisional), isFalse);
      // The next run says its own, where it began: a second before.
      expect(words, hasLength(6));
      expect(words[3].start.inMilliseconds, inInclusiveRange(10500, 12500));
      expect(
        harness.library.calls.where((call) => call.startsWith('session_n')),
        hasLength(2),
      );
      expect(harness.library.running, 1);
    });

    test('are not said twice by the one that hears them again', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.words = [for (var i = 0; i < 40; i++) 'w$i'];
      final listening = harness.recogniser(policy).listen('a', languages: [_en])
        ..begin();
      for (var i = 0; i < 20; i++) {
        await listening.hearAll(LiveSpeechHarness.speech(1));
      }
      var before = Duration.zero;
      for (final word in listening.speech.value.text.words) {
        expect(word.start, greaterThanOrEqualTo(before), reason: '$word');
        before = word.end - const Duration(milliseconds: 260);
      }
    });
  });

  group('what goes wrong', () {
    test('an engine that breaks down once is replaced', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.words = ['word'];
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(1));
      listening.pause();
      await LiveSpeechHarness.settle();
      harness.library.breakDown();
      await listening.hearAll(LiveSpeechHarness.speech(1));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.words, 'word word');
      expect(listening.stage, const LiveSpeechStage.done());
      expect(harness.engine.setups, hasLength(2));
      // Nobody sees it, but the log has it.
      expect(
        harness.engine.errors.single,
        isA<TinyasrException>().having(
          (error) => error.fault,
          'fault',
          TinyasrFault.crashed,
        ),
      );
    });

    test('an engine that did not open this time is a failure of this speech '
        'alone', () async {
      final harness = await LiveSpeechHarness.start(
        limits: const SpeechEnginePolicy(opensAgainAfter: Duration.zero),
      );
      harness.library.starts = false;
      Future<RecordListening> speak() async {
        final listening = harness.recogniser().listen('a', languages: [_en])
          ..begin();
        await listening.hearAll(LiveSpeechHarness.speech(1));
        listening.end();
        await LiveSpeechHarness.settle();
        return listening;
      }

      expect(
        (await speak()).stage,
        isA<LiveSpeechStage$Failed>().having(
          (stage) => stage.reason,
          'reason',
          isA<SpeechFailure$Failed>(),
        ),
      );
      expect(harness.errors, isNotEmpty);
      harness.library.starts = true;
      expect((await speak()).stage, const LiveSpeechStage.done());
    });

    test('an identifier that breaks is told to a log, and the text goes '
        'on', () async {
      final harness = await LiveSpeechHarness.start();
      final errors = <Object>[];
      final engine = SpeechEngine(
        policy: const SpeechEnginePolicy(),
        processor: const SpeechProcessor(),
        discard: harness.store.discard,
        open: (_) => _NoIdentifier(harness.library.recognizer()),
      );
      addTearDown(engine.dispose);
      final listening = DeviceRecordRecogniser(
        engine: engine,
        models: harness.store,
        policy: LiveSpeechPolicy.android,
        onError: (error, _) => errors.add(error),
      ).listen('a', languages: [_en, _de])..begin();
      await listening.hearAll(LiveSpeechHarness.speech(5));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.stage, const LiveSpeechStage.done());
      expect(listening.words, isNotEmpty);
      expect(errors, everyElement(isA<UnimplementedError>()));
      expect(errors, isNotEmpty);
    });

    test('without a library it says so', () async {
      final harness = await LiveSpeechHarness.start(
        library: FakeTinyasr(isAvailable: false),
      );
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(1));
      expect(
        listening.stage,
        const LiveSpeechStage.failed(SpeechFailure.unavailable()),
      );
    });

    test('an engine that is disposed takes no text away', () async {
      final harness = await LiveSpeechHarness.start();
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(1.7));
      listening.pause();
      await LiveSpeechHarness.settle();
      await harness.engine.engine.dispose();
      await listening.hearAll(LiveSpeechHarness.speech(.7));
      expect(
        listening.stage,
        const LiveSpeechStage.failed(SpeechFailure.unavailable()),
      );
      expect(listening.words, 'one two');
      final next = harness.recogniser().listen('b', languages: [_en])..begin();
      await next.hearAll(LiveSpeechHarness.speech(.7));
      expect(next.stage, listening.stage);
    });

    test('a model that will not load is no model', () async {
      final harness = await LiveSpeechHarness.start();
      harness.library.refusal = 'not a model';
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.speech(1));
      await harness.arrive();
      expect(
        listening.stage,
        const LiveSpeechStage.failed(
          SpeechFailure.noModel(language: _en, fetchFailed: true),
        ),
      );
    });

    test('silence needs no model', () async {
      final harness = await LiveSpeechHarness.start(here: {});
      final listening = harness.recogniser().listen('a', languages: [_en])
        ..begin();
      await listening.hearAll(LiveSpeechHarness.silence(1));
      listening.end();
      await LiveSpeechHarness.settle();
      expect(listening.stage, const LiveSpeechStage.done());
      expect(listening.words, isEmpty);
    });

    test('a list that did not come is asked for again', () async {
      final other = await LiveSpeechHarness.start(here: {}, isOffline: true);
      final listening = other.recogniser().listen('a', languages: [_en]);
      other.source.files = FakeSpeechModelSource.sample;
      listening.begin();
      await listening.hearAll(LiveSpeechHarness.speech(.7));
      await other.arrive();
      expect(listening.words, 'one');
    });
  });

  test('gives the engine no more than it can hear soon', () async {
    final harness = await LiveSpeechHarness.start();
    final engine = _Measured(harness.library.recognizer());
    final listening = DeviceRecordRecogniser(
      engine: SpeechEngine(
        policy: const SpeechEnginePolicy(),
        discard: harness.store.discard,
        open: (_) => engine,
      ),
      models: harness.store,
      policy: LiveSpeechPolicy.android,
    ).listen('a', languages: [_en]);
    LiveSpeechHarness.speech(60).forEach(listening.hear);
    listening.begin();
    await LiveSpeechHarness.settle();
    await LiveSpeechHarness.settle();
    expect(engine.given, greaterThan(16000 * 10));
    expect(engine.mostAhead, lessThan(16000 * 1.6));
  });
}

TinyasrCommitted _committed(String word, double at) => TinyasrCommitted([
  TinyasrWord(
    word,
    start: Duration(milliseconds: (at * 1000).round()),
    end: Duration(milliseconds: (at * 1000 + 300).round()),
  ),
]);

/// Measures how far what is given is ahead of what was heard.
final class _Measured implements TinyasrRecognizer, TinyasrLoadedModels {
  _Measured(this._recognizer);

  final TinyasrRecognizer _recognizer;
  late TinyasrLoadedModels _models;
  int given = 0;
  int mostAhead = 0;

  @override
  Future<TinyasrAvailability> availability() => _recognizer.availability();

  @override
  Future<TinyasrLoadedModels> loadModels({
    required TinyasrModelData recognizer,
    required TinyasrModelData voiceDetector,
    TinyasrModelData? paragraphs,
  }) async {
    _models = await _recognizer.loadModels(
      recognizer: recognizer,
      voiceDetector: voiceDetector,
      paragraphs: paragraphs,
    );
    return this;
  }

  @override
  TinyasrLiveRun startLive({
    required String language,
    int beam = 0,
    bool lowCpu = false,
    TinyasrContext? context,
  }) => _MeasuredRun(
    this,
    _models.startLive(
      language: language,
      beam: beam,
      lowCpu: lowCpu,
      context: context,
    ),
  );

  @override
  Future<void> unload() => _models.unload();

  @override
  Future<void> close() => _recognizer.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _MeasuredRun implements TinyasrLiveRun {
  _MeasuredRun(this._all, this._run);

  final _Measured _all;
  final TinyasrLiveRun _run;
  int _given = 0;
  int _heard = 0;

  @override
  late final Stream<TinyasrEvent> events = _run.events.map((event) {
    if (event case TinyasrProgress(:final position)) {
      _heard = position.inMilliseconds * 16;
    }
    return event;
  });

  @override
  void add(Float32List samples) {
    _all.given += samples.length;
    _given += samples.length;
    _all.mostAhead = math.max(_all.mostAhead, _given - _heard);
    _run.add(samples);
  }

  @override
  void finish() => _run.finish();

  @override
  Future<void> cancel() => _run.cancel();
}
