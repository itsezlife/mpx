import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mpx_cues/src/sample/decoded/read_file_vm.dart'
    if (dart.library.js_interop) 'package:mpx_cues/src/sample/decoded/read_file_js.dart'
    as environment_specific;
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/device_ringer.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';
import 'package:mpx_cues/src/sample/sample_policy.dart';
import 'package:mpx_cues/src/sample/sample_source.dart';

/// The [SampleHands] over a [SampleOutput]: it reads the files, one after
/// another, and keeps what the output made of them.
///
/// In a browser a [SampleSource.file] is a URL the page may read, as the
/// `blob:` one of a file its user chose.
final class DecodedSampleHands<S extends Object> implements SampleHands {
  /// Creates hands over [output] and [ringer], which they own.
  ///
  /// Assets come from [assets], the app's own when not given. A file of more
  /// than [largest] bytes is not opened.
  DecodedSampleHands(
    SampleOutput<S> output, {
    AssetBundle? assets,
    int largest = defaultLargest,
    DeviceRinger ringer = const DeviceRinger.none(),
  }) : _output = output,
       _assets = assets,
       _largest = largest,
       _ringer = ringer;

  /// The largest file unless told otherwise, 10 MB.
  static const int defaultLargest = 10 * 1024 * 1024;

  final SampleOutput<S> _output;
  final AssetBundle? _assets;
  final int _largest;
  final DeviceRinger _ringer;
  final Map<SampleSource, S> _samples = {};

  /// What was played and may still sound.
  final Map<SampleVoice, SampleSource> _voices = {};
  Future<void> _queue = Future.value();
  bool _isDisposed = false;

  @override
  RingerMode get ringer => _ringer.mode;

  @override
  bool get isQuiet => _ringer.isQuiet;

  @override
  Future<bool> load(SampleSource source) => _enqueue(() async {
    if (_isDisposed) return false;
    final sample = await _decode(source);
    if (sample == null) return false;
    if (_isDisposed) {
      _output.release(sample);
      return false;
    }
    _release(source);
    _samples[source] = sample;
    return true;
  });

  void _release(SampleSource source) {
    if (_samples.remove(source) case final sample?) _output.release(sample);
  }

  Future<S?> _decode(SampleSource source) async {
    try {
      final file = await switch (source) {
        SampleSource$Asset(:final key) => _asset(key),
        SampleSource$File(:final path) => environment_specific.$readFile(
          path,
          largest: _largest,
        ),
      };
      if (file == null || file.length > _largest) return null;
      return await _output.decode(file);
    } on Object {
      // Whatever went wrong with a file, a missing asset's Error included, it
      // is one that cannot be opened: the player reports it.
      return null;
    }
  }

  Future<Uint8List> _asset(String key) async =>
      Uint8List.sublistView(await (_assets ?? rootBundle).load(key));

  @override
  void unload(SampleSource source) {
    _release(source);
    for (final MapEntry(key: voice, value: played) in [..._voices.entries]) {
      if (played == source) voice.stop();
    }
    // Also what is being opened, or waits to be.
    unawaited(_enqueue(() async => _release(source)));
  }

  @override
  SampleVoice play(
    SampleSource source, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    final sample = _samples[source];
    if (sample == null) return const SampleVoice.silent();
    final voice = _output.play(sample, volume: volume, use: use);
    _voices[voice] = source;
    unawaited(voice.ended.whenComplete(() => _voices.remove(voice)));
    return voice;
  }

  Future<T> _enqueue<T>(Future<T> Function() work) {
    final done = _queue.then((_) => work());
    _queue = done;
    return done;
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _ringer.dispose();
    [..._samples.keys].forEach(_release);
    await _output.dispose();
  }
}
