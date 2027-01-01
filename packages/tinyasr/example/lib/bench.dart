import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tinyasr/tinyasr.dart';

/// Measures a recogniser over the models and the sounds in [folder], telling a
/// line at a time. Without Flutter, so that a command line runs it too.
final class Bench {
  Bench(this.folder, this.tell);

  /// Holds `en-ru-uk.tzf`, `silero_vad.onnx`, `tinylid.bin`, `tinypar.tpar` and
  /// the `.s16` files of the package's tests.
  final String folder;
  final void Function(String line) tell;

  static const _sounds = ['privet', 'da', 'two_sentences'];

  /// Runs everything.
  Future<void> run() async {
    final capacities = TinyasrCpu.capacities;
    final fast = fastCores(capacities);
    tell('library ${TinyasrLibrary.availability}');
    tell(
      '${Platform.operatingSystem}, ${Platform.numberOfProcessors} cores, '
      'rated $capacities, fast $fast',
    );
    final many = fast.isEmpty ? 4 : fast.length;
    for (final (threads, cores) in [
      (1, const <int>{}),
      if (fast.isNotEmpty) (1, {fast.first}),
      (many, const <int>{}),
      if (fast.isNotEmpty) (many, fast),
    ]) {
      await _measure(threads, cores);
    }
    tell('end');
  }

  /// The cores near the speed of the fastest; of one that is alone at the top
  /// the next ones too.
  static Set<int> fastCores(List<int> capacities) {
    if (capacities.isEmpty) return const {};
    final top = capacities.reduce(math.max);
    Set<int> above(double share) => {
      for (final (core, capacity) in capacities.indexed)
        if (capacity >= top * share) core,
    };
    final near = above(.9);
    return (near.length > 1 ? near : above(.6)).take(4).toSet();
  }

  Future<void> _measure(int threads, Set<int> cores) async {
    final name = '$threads threads${cores.isEmpty ? '' : ' on $cores'}';
    final sounds = {for (final sound in _sounds) sound: await _sound(sound)};
    // The longer one five times over: about 36 s.
    final long = List.filled(5, sounds['two_sentences']!);
    final seconds = long.first.length * long.length / 16000;

    final before = _memory;
    final recognizer = TinyasrRecognizer(threads: threads, cores: cores);
    final gap = _Gap();
    final watch = Stopwatch()..start();
    final models = await recognizer.loadModels(
      recognizer: _model('en-ru-uk.tzf'),
      voiceDetector: _model('silero_vad.onnx'),
      paragraphs: _model('tinypar.tpar'),
    );
    tell('$name: loaded in ${watch.elapsedMilliseconds} ms');

    watch.reset();
    await models
        .startFile(language: 'ru', sound: Stream.fromIterable(long))
        .events
        .drain<void>();
    tell(
      '$name: a file of ${seconds.toStringAsFixed(1)} s in '
      '${watch.elapsedMilliseconds} ms, '
      '${(seconds * 1000 / watch.elapsedMilliseconds).toStringAsFixed(1)} '
      'times as fast',
    );

    watch.reset();
    final live = models.startLive(language: 'ru');
    for (final sound in long) {
      for (var at = 0; at < sound.length; at += 1600) {
        live.add(
          Float32List.sublistView(sound, at, math.min(at + 1600, sound.length)),
        );
      }
    }
    live.finish();
    await live.events.drain<void>();
    tell(
      '$name: the same live, all at once, in ${watch.elapsedMilliseconds} ms',
    );
    final during = _memory;

    final cancelled = models.startFile(
      language: 'ru',
      sound: Stream.fromIterable(List.filled(50, sounds['two_sentences']!)),
    );
    final waits = <int>[];
    await cancelled.events.firstWhere((event) => event is TinyasrCommitted);
    watch.reset();
    await cancelled.cancel();
    waits.add(watch.elapsedMilliseconds);
    tell('$name: a cancel took ${waits.single} ms');

    for (final sound in _sounds.take(2)) {
      final said = <String>[];
      for (final events in [
        models
            .startFile(language: 'ru', sound: Stream.value(sounds[sound]!))
            .events,
        (models.startLive(language: 'ru')
              ..add(sounds[sound]!)
              ..finish())
            .events,
      ]) {
        said.add(
          TinyasrWord.textOf([
            await for (final event in events)
              if (event case TinyasrCommitted(:final words)) ...words,
          ]),
        );
      }
      tell('$name: $sound, as a file and live: $said');
    }

    final identifier = await recognizer.loadIdentifier(
      model: _model('tinylid.bin'),
      voiceDetector: _model('silero_vad.onnx'),
    );
    watch.reset();
    final language = await identifier.identify(
      sounds['two_sentences']!,
      candidates: ['en', 'ru', 'uk'],
    );
    tell('$name: ${watch.elapsedMilliseconds} ms to find $language');

    await recognizer.close();
    final longest = gap.end();
    await Future<void>.delayed(const Duration(seconds: 1));
    tell(
      '$name: memory $before MB before, $during with models, $_memory after; '
      'this isolate waited $longest ms at most',
    );
  }

  static int get _memory => ProcessInfo.currentRss ~/ (1024 * 1024);

  TinyasrModelData _model(String name) =>
      TinyasrModelData.file('$folder/$name');

  Future<Float32List> _sound(String name) async {
    final file = await File('$folder/$name.s16').readAsBytes();
    final data = ByteData.sublistView(file);
    return Float32List.fromList([
      for (var at = 0; at + 1 < file.length; at += 2)
        data.getInt16(at, Endian.little) / 32768,
    ]);
  }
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
