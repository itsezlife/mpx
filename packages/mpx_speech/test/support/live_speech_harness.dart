import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/src/models/speech_model_codec.dart';
import 'package:mpx_speech/testing.dart';
import 'package:tinyasr/testing.dart';

/// A recogniser over made-up models and a made-up library; everything between
/// them is real.
final class LiveSpeechHarness {
  LiveSpeechHarness._(this.source, this.storage, this.store, this.engine);

  static const SpokenLanguage en = SpokenLanguage('en');
  static const SpokenLanguage de = SpokenLanguage('de');
  static const SpokenLanguage uz = SpokenLanguage('uz');

  /// Starts it with the models [here].
  static Future<LiveSpeechHarness> start({
    Set<String> here = const {'detector', 'identifier', 'shared', 'own'},
    FakeTinyasr? library,
    SpeechFetchPolicy fetches = const SpeechFetchPolicy(goesOnAfter: []),
    bool isOffline = false,
    SpeechEnginePolicy limits = const SpeechEnginePolicy(),
  }) async {
    final storage = FakeSpeechModelStorage();
    for (final file in FakeSpeechModelSource.sample) {
      if (!here.contains(file.id)) continue;
      final part = await storage.part(file.sha256);
      await part.add(FakeSpeechModelSource.bytesOf(file));
      await storage.land(file, record: _recordOf(file));
    }
    final source = FakeSpeechModelSource();
    if (isOffline) source.files = null;
    final store = SpeechModelStore(
      storage: storage,
      source: source,
      policy: fetches,
    );
    final engine = FakeSpeechEngine(
      policy: limits,
      discard: store.discard,
      library:
          library ?? FakeTinyasr(languages: ['en', 'de', 'uz-Latn', 'uz-Cyrl']),
    );
    final harness = LiveSpeechHarness._(source, storage, store, engine);
    addTearDown(harness.dispose);
    await settle();
    return harness;
  }

  static String _recordOf(SpeechModelFile file) =>
      const SpeechModelFileCodec().encode(file);

  final FakeSpeechModelSource source;
  final FakeSpeechModelStorage storage;
  final SpeechModelStore store;
  final FakeSpeechEngine engine;

  /// What the recogniser told a log.
  final List<Object> errors = [];
  final LastHeardLanguage lastHeard = LastHeardLanguage.inMemory();

  FakeTinyasr get library => engine.library;

  DeviceRecordRecogniser recogniser([
    LiveSpeechPolicy policy = LiveSpeechPolicy.android,
  ]) => DeviceRecordRecogniser(
    engine: engine.engine,
    models: store,
    policy: policy,
    lastHeard: lastHeard,
    onError: (error, _) => errors.add(error),
  );

  /// Lets everything work until nothing is left to do.
  static Future<void> settle() => pumpEventQueue(times: 400);

  /// Lets every file arrive that is asked for.
  Future<void> arrive() async {
    await settle();
    while (source.reading.isNotEmpty) {
      source.arrive();
      await settle();
    }
  }

  void dispose() {
    store.dispose();
    engine.engine.dispose().ignore();
  }

  /// [seconds] of somebody speaking, in which the library says a word a second
  /// from a quarter of a second before: a tone with a short break in each half
  /// second, in blocks of 20 ms.
  static List<Float32List> speech(num seconds) => _blocks(
    seconds,
    (at) => at % 24000 < 18000 ? 0.3 * math.sin(at * 0.03) : 0,
  );

  /// [seconds] in which nobody speaks.
  static List<Float32List> silence(num seconds) => _blocks(seconds, (_) => 0);

  static List<Float32List> _blocks(num seconds, double Function(int) sample) =>
      [
        for (var block = 0; block < seconds * 50; block++)
          Float32List.fromList([
            for (var i = 0; i < 960; i++) sample(block * 960 + i),
          ]),
      ];
}

extension HearsAll on RecordListening {
  /// Gives all [blocks] and lets the recogniser work.
  Future<void> hearAll(List<Float32List> blocks) async {
    blocks.forEach(hear);
    await LiveSpeechHarness.settle();
  }

  String get words => speech.value.text.text;
  LiveSpeechStage get stage => speech.value.stage;
}
