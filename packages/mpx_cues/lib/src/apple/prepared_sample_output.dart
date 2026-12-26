import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_cues/src/apple/apple_cue_channel.dart';
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';

/// See [SampleOutput.prepared]. A sample is the number its file is open by on
/// the platform's side.
final class PreparedSampleOutput implements SampleOutput<int> {
  /// Creates the output.
  PreparedSampleOutput();

  /// Unlike a sample's number it is Dart's to give: a voice may be stopped
  /// before the platform answers. One count for all outputs of the app.
  static int _lastVoice = 0;

  final Set<int> _open = {};
  final Set<_PreparedVoice> _voices = {};
  bool _isDisposed = false;

  @override
  Future<int?> decode(Uint8List file) async {
    if (_isDisposed) return null;
    final sample = await AppleCueChannel.call<int>('open', file);
    if (sample == null) return null;
    _open.add(sample);
    if (!_isDisposed) return sample;
    release(sample);
    return null;
  }

  @override
  SampleVoice play(
    int sample, {
    required double volume,
    SampleUse use = SampleUse.feedback,
  }) {
    if (_isDisposed) return const SampleVoice.silent();
    final voice = _PreparedVoice(++_lastVoice, sample, volume);
    _voices.add(voice);
    unawaited(voice.ended.whenComplete(() => _voices.remove(voice)));
    return voice;
  }

  @override
  void release(int sample) {
    if (_open.remove(sample)) {
      unawaited(AppleCueChannel.call<void>('close', sample));
    }
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final voice in [..._voices]) {
      voice.stop();
    }
    [..._open].forEach(release);
  }
}

final class _PreparedVoice implements SampleVoice {
  _PreparedVoice(this._id, int sample, double volume)
    : ended = _play(_id, sample, volume);

  final int _id;

  @override
  final Future<bool> ended;

  static Future<bool> _play(int id, int sample, double volume) async =>
      await AppleCueChannel.call<bool>('play', {
        'sample': sample,
        'voice': id,
        'volume': volume,
      }) ??
      false;

  @override
  void stop() => unawaited(AppleCueChannel.call<void>('stop', _id));
}
