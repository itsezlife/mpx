import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech_bench/folder_model_source.dart';

/// Measures live speech: how long after a word it is written, what the sound
/// costs the isolate that gives it, how fast the engine catches up, and the
/// memory over ten minutes of silence with the engine begun anew and without.
final class LiveBench {
  /// Creates the bench.
  LiveBench(this.folder, this.tell);

  /// Holds the models, and `two_sentences.s16` of `tinyasr`'s tests.
  final String folder;

  /// Takes a line at a time.
  final void Function(String line) tell;

  static const int _rate = OggOpusCodec.sampleRate;

  /// 20 ms, as a microphone gives them.
  static const int _block = _rate ~/ 50;

  static const _ru = SpokenLanguage('ru');

  late final SpeechEngine _engine;
  late final SpeechModelStore _models;

  /// Runs everything.
  Future<void> run() async {
    final platform = Platform.isAndroid
        ? SoundPlatform.android
        : Platform.isIOS
        ? SoundPlatform.ios
        : SoundPlatform.desktop;
    final policy = LiveSpeechPolicy.of(platform);
    final here = await Directory.systemTemp.createTemp('speech_bench');
    _models = SpeechModelStore(
      storage: SpeechModelStorage(here.path),
      source: FolderModelSource(folder),
      onError: (error, _) => tell('$error'),
    );
    _engine = SpeechEngine(
      policy: SpeechEnginePolicy.of(platform),
      discard: _models.discard,
      onError: (error, _) => tell('$error'),
    );
    try {
      tell(
        '${Platform.operatingSystem}, '
        '${_engine.policy.setupOn(SpeechProcessor.current)}',
      );
      await _models.lookAgain();
      await _models
          .deliver(modelId: const SpeechModelId('en-ru-uk'), isAsked: true)
          .drain<void>();
      final voice = await _voice();
      await _pace(policy, voice);
      await _catchUp(policy, voice);
      await _silence('begun anew', policy, voice);
      await _silence(
        'never begun anew',
        policy.copyWith(renewsAfter: () => null),
        voice,
      );
    } finally {
      await _engine.dispose();
      _models.dispose();
      await here.delete(recursive: true);
    }
    tell('end');
  }

  RecordListening _listen(LiveSpeechPolicy policy) => DeviceRecordRecogniser(
    engine: _engine,
    models: _models,
    policy: policy,
  ).listen('bench', languages: const [_ru])..pickLanguage(_ru);

  /// As it is spoken: how long after its end each word is first there, and
  /// stays as it is.
  Future<void> _pace(LiveSpeechPolicy policy, Float32List voice) async {
    final listening = _listen(policy)..begin();
    final shown = <int>[];
    final settled = <int>[];
    final since = Stopwatch();
    listening.speech.addListener(() {
      final now = since.elapsed;
      final words = listening.speech.value.text.words;
      final sure = words.where((word) => !word.isProvisional).length;
      for (var i = shown.length; i < words.length; i++) {
        shown.add((now - words[i].end).inMilliseconds);
      }
      for (var i = settled.length; i < sure; i++) {
        settled.add((now - words[i].end).inMilliseconds);
      }
    });
    // The engine is ready before the first word, as with a model in memory.
    listening.hear(Float32List(_block));
    await _until(
      listening,
      (speech) => speech.stage is LiveSpeechStage$Listening,
    );
    final gives = Stopwatch();
    var given = 0;
    final end = voice.length * 4;
    since.start();
    while (given < end) {
      final due = since.elapsedMicroseconds * _rate ~/ 1000000;
      gives.start();
      while (given < math.min(due, end)) {
        final at = given % voice.length;
        final to = math.min(at + _block, voice.length);
        listening.hear(Float32List.sublistView(voice, at, to));
        given += to - at;
      }
      gives.stop();
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    listening.end();
    final ended = since.elapsedMilliseconds;
    await _until(listening, (speech) => speech.stage.isOver);
    tell(
      'a word is there after ${_spread(shown)} ms, and stays after '
      '${_spread(settled)} ms; the last words ${since.elapsedMilliseconds - ended} '
      'ms after the end',
    );
    tell(
      'a second of sound takes '
      '${(gives.elapsedMicroseconds / (end / _rate) / 1000).toStringAsFixed(2)} '
      'ms of this isolate',
    );
  }

  /// Two minutes that were kept are asked for.
  Future<void> _catchUp(LiveSpeechPolicy policy, Float32List voice) async {
    final listening = _listen(policy);
    final count = 120 * _rate ~/ voice.length;
    for (var i = 0; i < count; i++) {
      listening.hear(voice);
    }
    final watch = Stopwatch()..start();
    listening.begin();
    await _until(listening, (speech) => !speech.text.isEmpty);
    final first = watch.elapsedMilliseconds;
    listening.end();
    await _until(listening, (speech) => speech.stage.isOver);
    tell(
      '${count * voice.length ~/ _rate} s that were kept: first words after '
      '$first ms, all after ${watch.elapsedMilliseconds} ms',
    );
  }

  /// Ten minutes of a quiet room, ten times as fast, after some words.
  Future<void> _silence(
    String name,
    LiveSpeechPolicy policy,
    Float32List voice,
  ) async {
    final random = math.Random(1);
    final room = Float32List.fromList([
      for (var i = 0; i < 5 * _rate; i++) (random.nextDouble() - .5) * .002,
    ]);
    final listening = _listen(policy)
      ..begin()
      ..hear(voice);
    await Future<void>.delayed(const Duration(seconds: 3));
    final memory = [_memory];
    for (var i = 1; i <= 120; i++) {
      listening.hear(room);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (i % 24 == 0) memory.add(_memory);
    }
    listening
      ..hear(voice)
      ..end();
    await _until(listening, (speech) => speech.stage.isOver);
    tell(
      'silence, $name: memory $memory MB every two minutes, '
      '${listening.speech.value.text.words.length} words',
    );
  }

  static String _spread(List<int> times) {
    final sorted = [...times]..sort();
    return sorted.isEmpty
        ? '-'
        : '${sorted[sorted.length ~/ 2]} (${sorted.first} to ${sorted.last})';
  }

  static Future<void> _until(
    RecordListening listening,
    bool Function(LiveSpeech speech) test,
  ) async {
    while (!test(listening.speech.value)) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  Future<Float32List> _voice() async {
    final bytes = await File('$folder/two_sentences.s16').readAsBytes();
    final data = ByteData.sublistView(bytes);
    return Float32List.fromList([
      for (var at = 0; at + 1 < bytes.length; at += 2)
        for (var i = 0; i < 3; i++) data.getInt16(at, Endian.little) / 32768,
    ]);
  }

  static int get _memory => ProcessInfo.currentRss ~/ (1024 * 1024);
}
