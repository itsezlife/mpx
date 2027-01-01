import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';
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
    expect(harness.library.calls, isNot(contains('sessionNew')));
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
  });
}
