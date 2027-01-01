import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech_bench/folder_model_source.dart';

/// Writes down a recording of twelve minutes, once alone and once interrupted,
/// and looks at the memory before, during and after. Tells a line at a time.
final class Bench {
  Bench(this.folder, this.tell);

  /// Holds the models, and `two_sentences.s16` of `tinyasr`'s tests.
  final String folder;
  final void Function(String line) tell;

  static const _length = Duration(minutes: 12);
  static const _unloadsAfter = Duration(seconds: 3);

  /// Runs everything.
  Future<void> run() async {
    final platform = Platform.isAndroid
        ? SoundPlatform.android
        : Platform.isIOS
        ? SoundPlatform.ios
        : SoundPlatform.desktop;
    final policy = SpeechEnginePolicy.of(
      platform,
    ).copyWith(unloadsAfter: () => _unloadsAfter);
    final processor = SpeechProcessor.current;
    tell('${Platform.operatingSystem}, $processor');
    tell('${policy.setupOn(processor)}');

    final here = await Directory.systemTemp.createTemp('speech_bench');
    late final SpeechModelStore models;
    final engine = SpeechEngine(
      policy: policy,
      discard: (file) => models.discard(file),
      onError: (error, _) => tell('$error'),
    );
    models = SpeechModelStore(
      storage: SpeechModelStorage(here.path),
      source: FolderModelSource(folder),
      onError: (error, _) => tell('$error'),
    );
    final recogniser = DeviceClipRecogniser(
      engine: engine,
      models: models,
      codec: LibopusCodec(),
      onError: (error, _) => tell('$error'),
    );
    try {
      tell('library ${await engine.checkAvailability()}');
      final file = await _recording();
      tell('$_length of speech in ${file.length ~/ 1024} KB');
      SpokenClip clip(Object key) => SpokenClip(
        key: key,
        mimeType: 'audio/ogg',
        duration: _length,
        open: () async => ClipFile.bytes(file),
      );
      await models.lookAgain();
      await models
          .deliver(modelId: const SpeechModelId('en-ru-uk'), isAsked: true)
          .drain<void>();
      await _quiet();
      final before = _memory;

      final gap = _Gap();
      final alone = await _hear('alone', recogniser.hear(clip('alone')));
      final during = _memory;
      tell('this isolate waited ${gap.end()} ms at most');
      tell('$alone words');

      await Future<void>.delayed(_unloadsAfter + const Duration(seconds: 2));
      tell('memory $before MB before, $during during, $_memory unloaded');

      await _hear(
        'interrupted after 5 s',
        recogniser.hear(clip('interrupted')),
        onText: () async {
          await Future<void>.delayed(const Duration(seconds: 5));
          final live = engine.turn(SpeechPriority.live);
          await Future<void>.delayed(const Duration(seconds: 1));
          await live.end();
        },
      );
    } finally {
      await recogniser.dispose();
      await engine.dispose();
      models.dispose();
      await here.delete(recursive: true);
    }
    await _quiet();
    tell('memory $_memory MB at the end');
    tell('end');
  }

  /// How many words there are in the end.
  Future<int> _hear(
    String name,
    Stream<ClipHearing> hearing, {
    Future<void> Function()? onText,
  }) async {
    final watch = Stopwatch()..start();
    int? first;
    var texts = 0;
    var waits = -1;
    var words = 0;
    await for (final event in hearing) {
      switch (event) {
        case ClipHearing$Waiting():
          waits++;
        case ClipHearing$Hearing(:final text) when !text.isEmpty:
          texts++;
          if (first == null) {
            first = watch.elapsedMilliseconds;
            unawaited(onText?.call());
          }
        case ClipHearing$Heard(:final speech):
          words = speech.text.words.length;
          final took = watch.elapsedMilliseconds;
          tell(
            '$name: $took ms in ${speech.language}, '
            '${(_length.inMilliseconds / took).toStringAsFixed(1)} times as '
            'fast, first text after $first ms, $texts texts, waited again '
            '$waits times',
          );
        case ClipHearing$Failed(:final reason):
          tell('$name: $reason after ${watch.elapsedMilliseconds} ms');
        case ClipHearing$Downloading() || ClipHearing$Hearing():
          break;
      }
    }
    return words;
  }

  /// The two sentences over and over, as a voice message.
  Future<Uint8List> _recording() async {
    final bytes = await File('$folder/two_sentences.s16').readAsBytes();
    final data = ByteData.sublistView(bytes);
    final voice = Float32List.fromList([
      for (var at = 0; at + 1 < bytes.length; at += 2)
        for (var i = 0; i < 3; i++) data.getInt16(at, Endian.little) / 32768,
    ]);
    final encoder = await LibopusCodec().startEncoder(
      const OggOpusSettings(bitrate: 32000, tuning: OggOpusTuning.voice),
    );
    final file = BytesBuilder(copy: false);
    var left = _length.inSeconds * OggOpusCodec.sampleRate;
    while (left > 0) {
      final count = math.min(left, voice.length);
      file.add(await encoder.add(Float32List.sublistView(voice, 0, count)));
      left -= count;
    }
    file.add(await encoder.finish());
    return file.takeBytes();
  }

  static Future<void> _quiet() =>
      Future<void>.delayed(const Duration(seconds: 2));

  static int get _memory => ProcessInfo.currentRss ~/ (1024 * 1024);
}

/// The longest an isolate did not get to a timer that is due each millisecond.
final class _Gap {
  _Gap() {
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) => _look());
  }

  late final Timer _timer;
  final Stopwatch _watch = Stopwatch()..start();
  int _last = 0;
  int _longest = 0;

  void _look() {
    final now = _watch.elapsedMilliseconds;
    _longest = math.max(_longest, now - _last);
    _last = now;
  }

  int end() {
    _look();
    _timer.cancel();
    return _longest;
  }
}
