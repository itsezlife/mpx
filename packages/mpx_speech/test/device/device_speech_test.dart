/// Speech on the device, from one that started nothing to a recording that is
/// heard.
///
/// **Seam:** `DeviceSpeech`, over a made-up library and models in memory.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';
import 'package:tinyasr/testing.dart';

import '../support/live_speech_harness.dart';

const _en = SpokenLanguage('en');
const _de = SpokenLanguage('de');

void main() {
  late FakeTinyasr library;
  late FakeSpeechModelSource source;
  late FakeSpeechModelStorage storage;
  late ValueNotifier<bool> isHot;
  late List<Object> errors;
  late int opens;

  setUp(() {
    library = FakeTinyasr(languages: ['en', 'de']);
    source = FakeSpeechModelSource();
    storage = FakeSpeechModelStorage();
    isHot = ValueNotifier(false);
    errors = [];
    opens = 0;
  });

  DeviceSpeech make({SoundPlatform platform = SoundPlatform.android}) {
    final policy = DeviceSpeechPolicy.of(platform);
    final speech = DeviceSpeech(
      policy: policy.copyWith(
        engine: policy.engine.copyWith(opensAgainAfter: Duration.zero),
      ),
      storage: storage,
      source: source,
      isHot: isHot,
      codec: FakeOggOpusCodec(),
      candidates: () => const [_en],
      processor: const SpeechProcessor(),
      onError: (error, _) => errors.add(error),
      open: (_) {
        opens++;
        return library.recognizer();
      },
    );
    addTearDown(speech.dispose);
    return speech;
  }

  SpokenClip clip() => SpokenClip(
    key: 'voice',
    mimeType: 'audio/ogg',
    open: () async => ClipFile.bytes(
      FakeOggOpusCodec.fileOf(
        Float32List.fromList([
          for (final block in LiveSpeechHarness.speech(3)) ...block,
        ]),
      ),
    ),
  );

  Future<void> arrive() async {
    await LiveSpeechHarness.settle();
    while (source.reading.isNotEmpty) {
      source.arrive();
      await LiveSpeechHarness.settle();
    }
  }

  Future<ClipHearing> hear(DeviceSpeech speech) async {
    final last = speech.recogniser.hear(clip(), language: _en).last;
    await arrive();
    return last;
  }

  test('made, it has started nothing, and a recording may be asked '
      'for', () async {
    final speech = make();
    await LiveSpeechHarness.settle();
    expect(opens, 0);
    expect(source.asked, 0);
    expect(speech.live.value, isNull);
    expect(speech.recogniser.refusalOf(clip()), isNull);
  });

  test('started, it knows the engine and the models, and fetched '
      'none', () async {
    final speech = make();
    await speech.start();
    expect(speech.live.value, isNotNull);
    expect(speech.models?.state.value.listing, SpeechModelsListing.listed);
    expect(source.reads, isEmpty);
  });

  test('a recording asked for first starts it, and is heard', () async {
    final speech = make();
    expect(await hear(speech), isA<ClipHearing$Heard>());
    expect(opens, 1);
    expect(speech.live.value, isNotNull);
  });

  test('who speaks is written down with a model fetched for it', () async {
    final speech = make();
    await speech.start();
    final listening = speech.live.value!.listen('a', languages: const [_de])
      ..begin();
    LiveSpeechHarness.speech(3).forEach(listening.hear);
    await arrive();
    listening.end();
    await LiveSpeechHarness.settle();
    expect(listening.words, isNotEmpty);
    expect(listening.stage, const LiveSpeechStage.done());
  });

  test('without an engine nothing is heard, and everybody is told', () async {
    library.isAvailable = false;
    final speech = make();
    var told = 0;
    speech.recogniser.refusals.addListener(() => told++);
    final early = speech.recogniser.hear(clip()).last;
    await speech.start();
    expect(await early, const ClipHearing.failed(SpeechFailure.unavailable()));
    expect(told, 1);
    expect(
      speech.recogniser.refusalOf(clip()),
      const SpeechFailure.unavailable(),
    );
    expect(speech.live.value, isNull);
    expect(speech.models?.state.value.listing, SpeechModelsListing.unavailable);
    await speech.start();
    expect(opens, 1);
  });

  test('an engine that did not open at the start is there at the next '
      'use', () async {
    library.starts = false;
    final speech = make();
    await speech.start();
    expect(errors, isNotEmpty);
    expect(speech.models?.state.value.listing, SpeechModelsListing.failed);
    // Everything can still be asked for, and fails for this time alone.
    expect(speech.recogniser.refusalOf(clip()), isNull);
    expect(speech.live.value, isNotNull);
    await LiveSpeechHarness.settle();
    expect(
      await hear(speech),
      isA<ClipHearing$Failed>().having(
        (hearing) => hearing.reason,
        'reason',
        isA<SpeechFailure$Failed>(),
      ),
    );

    library.starts = true;
    await LiveSpeechHarness.settle();
    expect(await hear(speech), isA<ClipHearing$Heard>());
    expect(speech.models?.state.value.listing, SpeechModelsListing.listed);
  });

  test('where nothing can be kept nothing is heard', () async {
    storage.isMissing = true;
    for (final speech in [make(), const DeviceSpeech.none()]) {
      await speech.start();
      expect(
        speech.recogniser.refusalOf(clip()),
        const SpeechFailure.unavailable(),
      );
      expect(
        await speech.recogniser.hear(clip()).last,
        const ClipHearing.failed(SpeechFailure.unavailable()),
      );
      expect(speech.live.value, isNull);
      await speech.dispose();
    }
  });

  test('a hot device hears no recording until it cooled', () async {
    isHot.value = true;
    final speech = make();
    var isOver = false;
    final last = speech.recogniser.hear(clip(), language: _en).last;
    last.whenComplete(() => isOver = true).ignore();
    await arrive();
    expect(isOver, isFalse);
    isHot.value = false;
    expect(await last, isA<ClipHearing$Heard>());
  });

  test('disposed of twice, and while it starts, it is over', () async {
    final speech = make();
    final told = <RecordRecogniser?>[];
    await speech.start();
    speech.live.addListener(() => told.add(speech.live.value));
    await [speech.start(), speech.dispose(), speech.dispose()].wait;
    expect(told, [null]);
    expect(library.loaded, 0);
  });
}
