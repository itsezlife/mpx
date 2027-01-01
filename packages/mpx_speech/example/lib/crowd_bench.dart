import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech_bench/folder_model_source.dart';
import 'package:tinyasr/tinyasr.dart';

/// Measures the memory over sounds in which the library finds no end of a
/// sentence: many voices at once, and speech in a language it does not write.
/// Each is heard live as the policy has it, live without its limit, as a
/// recording, and by the library alone.
///
/// The process ends when it takes more than [_most] MB.
final class CrowdBench {
  /// Creates the bench. With [only] it runs the cases whose name begins so.
  CrowdBench(this.folder, this.tell, {this.only = '', this.seconds = 120});

  /// Holds the models, and `two_sentences.s16` of `tinyasr`'s tests.
  final String folder;

  /// Takes a line at a time.
  final void Function(String line) tell;

  /// How the names of the cases to run begin.
  final String only;

  /// How long each sound is.
  final int seconds;

  static const int _rate = OggOpusCodec.sampleRate;
  static const int _most = 1500;

  static const _ru = SpokenLanguage('ru');
  static const _en = SpokenLanguage('en');

  late final SpeechEngine _engine;
  late final SpeechModelStore _models;

  int _peak = 0;
  final Stopwatch _lately = Stopwatch()..start();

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
      policy: SpeechEnginePolicy.of(
        platform,
      ).copyWith(unloadsAfter: () => const Duration(milliseconds: 200)),
      discard: _models.discard,
      onError: (error, _) => tell('$error'),
    );
    final watch = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final memory = _memory;
      _peak = math.max(_peak, memory);
      if (_lately.elapsed > const Duration(seconds: 15)) {
        _lately.reset();
        tell('  $memory MB');
      }
      if (memory < _most) return;
      tell('stopped at $memory MB');
      exit(1);
    });
    try {
      await _models.lookAgain();
      await _models
          .deliver(modelId: const SpeechModelId('en-ru-uk'), isAsked: true)
          .drain<void>();
      final voice = await _voice();
      final sounds = <(String, Float32List Function(), SpokenLanguage)>[
        ('speech', () => _mix([voice], loud: 1), _ru),
        ('speech without pauses', () => _mix([_tight(voice)], loud: 1), _ru),
        ('noise', _noise, _ru),
        ('music', _music, _ru),
        (
          'four voices',
          () => _mix([
            voice,
            for (final speed in [.9, 1.1, .82]) _warped(voice, speed),
          ]),
          _ru,
        ),
        ('another language', () => _mix([_tight(voice)], loud: 1), _en),
      ];
      final ways =
          <
            (
              String,
              Future<(SpokenText, int)> Function(Float32List, SpokenLanguage),
            )
          >[
            ('live', (sound, language) => _live(policy, sound, language)),
            ('recording', _recording),
            (
              'live, never begun anew',
              (sound, language) => _live(
                policy.copyWith(renewsAfter: () => null),
                sound,
                language,
              ),
            ),
            ('library', _library),
          ];
      for (final (name, sound, language) in sounds) {
        for (final (way, hear) in ways) {
          if (!'$name: $way|'.startsWith(only)) continue;
          final made = sound();
          await _measure('$name: $way', () => hear(made, language));
        }
      }
    } finally {
      watch.cancel();
      await _engine.dispose();
      _models.dispose();
      await here.delete(recursive: true);
    }
    tell('end');
  }

  Future<void> _measure(
    String name,
    Future<(SpokenText, int)> Function() hear,
  ) async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final before = _peak = _memory;
    final watch = Stopwatch()..start();
    final (text, longest) = await hear();
    tell(
      '$name: $before MB before, $_peak at most, ${text.words.length} words, '
      '${longest == 0 ? '' : 'the longest without a committed one $longest ms, '}'
      'in ${watch.elapsedMilliseconds} ms; text ${text.text.hashCode}',
    );
  }

  /// The text, and the longest stretch of sound without a committed word.
  Future<(SpokenText, int)> _live(
    LiveSpeechPolicy policy,
    Float32List sound,
    SpokenLanguage language,
  ) async {
    final listening =
        DeviceRecordRecogniser(
            engine: _engine,
            models: _models,
            policy: policy,
          ).listen('bench')
          ..pickLanguage(language)
          ..begin();
    final done = Completer<void>();
    var longest = 0;
    listening.speech.addListener(() {
      final LiveSpeech(:text, :stage) = listening.speech.value;
      if (stage.isOver && !done.isCompleted) done.complete();
      final sure = text.words.where((word) => !word.isProvisional).lastOrNull;
      final last = text.words.lastOrNull?.end ?? Duration.zero;
      longest = math.max(
        longest,
        (last - (sure?.end ?? Duration.zero)).inMilliseconds,
      );
    });
    listening
      ..hear(sound)
      ..end();
    await done.future;
    return (listening.speech.value.text, longest);
  }

  /// The library alone. It takes the isolate, so the memory is looked at here.
  Future<(SpokenText, int)> _library(
    Float32List sound,
    SpokenLanguage language,
  ) async {
    final library = await TinyasrLibrary.open();
    final models = library.loadModels(
      recognizer: TinyasrModelData.file('$folder/en-ru-uk.tzf'),
      voiceDetector: TinyasrModelData.file('$folder/silero_vad.onnx'),
    )..setThreads(4);
    final session = models.startSession(language: language.tag, beam: 4);
    final words = <SpokenWord>[];
    var longest = 0;
    const piece = 5120;
    final heard = Float32List(sound.length ~/ 3);
    for (var i = 0; i < heard.length; i++) {
      heard[i] = sound[i * 3];
    }
    for (var at = 0; at < heard.length; at += piece) {
      final end = math.min(at + piece, heard.length);
      for (final event in session.push(
        Float32List.sublistView(heard, at, end),
      )) {
        if (event case TinyasrCommitted(words: final more)) {
          words.addAll([
            for (final word in more)
              SpokenWord(word.text, start: word.start, end: word.end),
          ]);
        }
      }
      final sure = words.lastOrNull?.end.inMilliseconds ?? 0;
      longest = math.max(longest, end ~/ 16 - sure);
      final memory = _memory;
      _peak = math.max(_peak, memory);
      if (memory >= _most) {
        tell('stopped at $memory MB, after ${end ~/ 16000} s');
        exit(1);
      }
    }
    session.close();
    models.close();
    return (SpokenText(words), longest);
  }

  Future<(SpokenText, int)> _recording(
    Float32List sound,
    SpokenLanguage language,
  ) async {
    final encoder = await LibopusCodec().startEncoder(
      const OggOpusSettings(bitrate: 32000, tuning: OggOpusTuning.voice),
    );
    final file = BytesBuilder(copy: false)
      ..add(await encoder.add(sound))
      ..add(await encoder.finish());
    final bytes = file.takeBytes();
    final recogniser = DeviceClipRecogniser(
      engine: _engine,
      models: _models,
      codec: LibopusCodec(),
    );
    final last = await recogniser
        .hear(
          SpokenClip(
            key: 'bench',
            mimeType: 'audio/ogg',
            open: () async => ClipFile.bytes(bytes),
          ),
          language: language,
        )
        .last;
    await recogniser.dispose();
    return switch (last) {
      ClipHearing$Heard(:final speech) => (speech.text, 0),
      _ => (const SpokenText(), 0),
    };
  }

  /// [voices] over and over, each from another place.
  Float32List _mix(List<Float32List> voices, {double loud = .3}) => _sound((i) {
    var sum = 0.0;
    for (final (k, voice) in voices.indexed) {
      sum += voice[(i + k * 70368) % voice.length];
    }
    return sum * loud;
  });

  Float32List _sound(double Function(int sample) at) {
    final sound = Float32List(seconds * _rate);
    for (var i = 0; i < sound.length; i++) {
      sound[i] = at(i).clamp(-1.0, 1.0);
    }
    return sound;
  }

  static Float32List _warped(Float32List voice, double speed) =>
      Float32List.fromList([
        for (var at = 0.0; at < voice.length - 1; at += speed)
          voice[at.floor()],
      ]);

  /// [voice] without what is quiet in it.
  static Float32List _tight(Float32List voice) {
    const frame = _rate * 30 ~/ 1000;
    final loud = <double>[];
    for (var at = 0; at + frame <= voice.length; at += frame) {
      final piece = Float32List.sublistView(voice, at, at + frame);
      final power = piece.fold<double>(0, (sum, x) => sum + x * x) / frame;
      if (power > 1e-4) loud.addAll(piece);
    }
    return Float32List.fromList(loud);
  }

  Float32List _noise() {
    final random = math.Random(3);
    var last = 0.0;
    return _sound((_) => last = last * .97 + (random.nextDouble() - .5) * .1);
  }

  /// A tune on a plucked string, four tones a second.
  Float32List _music() {
    const tune = [0, 4, 7, 12, 9, 5, 2, 7];
    var phase = 0.0;
    return _sound((i) {
      final tone = tune[i ~/ (_rate ~/ 4) % tune.length];
      phase += 2 * math.pi * 220 * math.pow(2, tone / 12) / _rate;
      final falls = math.exp(-(i % (_rate ~/ 4)) / (_rate / 5));
      return .15 *
          falls *
          (math.sin(phase) +
              .5 * math.sin(2 * phase) +
              .3 * math.sin(3 * phase));
    });
  }

  Future<Float32List> _voice() async {
    final bytes = await File('$folder/two_sentences.s16').readAsBytes();
    final data = ByteData.sublistView(bytes);
    return Float32List.fromList([
      for (var at = 0; at + 1 < bytes.length; at += 2)
        for (var i = 0; i < 3; i++) data.getInt16(at, Endian.little) / 32768,
    ]);
  }

  /// What the system counts against the process. On Apple's systems that is not
  /// the resident memory, which falls when other processes want some.
  static int get _memory =>
      (Platform.isMacOS || Platform.isIOS
          ? _footprint()
          : ProcessInfo.currentRss) ~/
      (1024 * 1024);

  static final int Function(int pid, int flavor, Pointer<Uint64> usage)
  _usageOf = DynamicLibrary.process()
      .lookupFunction<
        Int Function(Int, Int, Pointer<Uint64>),
        int Function(int, int, Pointer<Uint64>)
      >('proc_pid_rusage');

  static final Pointer<Uint64> _usage = calloc<Uint64>(64);

  static int _footprint() {
    // `ri_phys_footprint` of `rusage_info_v0`: after the id of 16 bytes, seven
    // numbers in.
    if (_usageOf(pid, 0, _usage) != 0) return ProcessInfo.currentRss;
    return _usage[9];
  }
}
