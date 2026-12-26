import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';

/// See [SampleOutput.mixed].
final class MixedSampleOutput implements SampleOutput<SoundSamples> {
  /// Creates the output.
  MixedSampleOutput(
    this._layer, {
    OggOpusCodec? codec,
    Duration longest = defaultLongest,
  }) : _codec = codec,
       _longest = longest;

  /// The longest sound that is read unless told otherwise. It is kept in
  /// memory whole.
  static const Duration defaultLongest = Duration(minutes: 10);

  final SoundDeviceLayer _layer;
  final OggOpusCodec? _codec;
  final Duration _longest;
  final Set<_MixedVoice> _voices = {};
  bool _isDisposed = false;

  @override
  Future<SoundSamples?> decode(Uint8List file) async {
    if (_codec case final codec? when codec.isAvailable) {
      try {
        // Before the layer: its MP3 reader may find a frame in anything.
        return await _decodeOgg(codec, file);
      } on OggOpusFailed {
        // Another kind of file.
      }
    }
    return _layer.decode(file, longest: _longest);
  }

  Future<SoundSamples?> _decodeOgg(OggOpusCodec codec, Uint8List file) async {
    final decoder = await codec.openDecoder(file);
    try {
      final length = decoder.length;
      if (length >
          _longest.inMicroseconds *
              OggOpusCodec.sampleRate ~/
              Duration.microsecondsPerSecond) {
        return null;
      }
      final values = await decoder.read(length);
      return values.isEmpty
          ? null
          : SoundSamples(values, channels: decoder.channels);
    } finally {
      await decoder.close();
    }
  }

  @override
  SampleVoice play(
    SoundSamples sample, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    if (_isDisposed) return const SampleVoice.silent();
    final voice = _MixedVoice(
      _layer.play(sample.values, channels: sample.channels, gain: volume),
    );
    _voices.add(voice);
    voice.ended.whenComplete(() => _voices.remove(voice)).ignore();
    return voice;
  }

  @override
  void release(SoundSamples sample) {}

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    for (final voice in [..._voices]) {
      voice.stop();
    }
  }
}

final class _MixedVoice implements SampleVoice {
  const _MixedVoice(this._source);

  final SoundSource _source;

  @override
  Future<bool> get ended => _source.ended;

  @override
  void stop() => _source.stop();
}
