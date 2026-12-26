import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_cues/src/channel/cue_channel.dart';
import 'package:mpx_cues/src/sample/decoded/sample_output.dart';
import 'package:mpx_cues/src/sample/sample_hands.dart';
import 'package:mpx_cues/src/sample/sample_player.dart';

/// The [SampleOutput] over the system's own players, behind [CueChannel]. A
/// sample is the number its file is open by on the platform's side.
final class ChannelSampleOutput implements SampleOutput<int> {
  /// Creates the output. [open] gives what a file crosses as, and [play] what
  /// a play says besides the sample, the voice and the volume.
  ChannelSampleOutput({
    Object Function(Uint8List file) open = _asItIs,
    Map<String, Object> Function(SampleUse use) play = _nothing,
  }) : _openWith = open,
       _playWith = play;

  static Object _asItIs(Uint8List file) => file;

  static Map<String, Object> _nothing(SampleUse use) => const {};

  /// Unlike a sample's number it is Dart's to give: a voice may be stopped
  /// before the platform answers. One count for all outputs of the app.
  static int _lastVoice = 0;

  final Object Function(Uint8List file) _openWith;
  final Map<String, Object> Function(SampleUse use) _playWith;
  final Set<int> _open = {};
  final Set<_ChannelVoice> _voices = {};
  bool _isDisposed = false;

  @override
  Future<int?> decode(Uint8List file) async {
    if (_isDisposed) return null;
    final sample = await CueChannel.call<int>('open', _openWith(file));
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
    final id = ++_lastVoice;
    final voice = _ChannelVoice(id, {
      'sample': sample,
      'voice': id,
      'volume': volume,
      ..._playWith(use),
    });
    _voices.add(voice);
    unawaited(voice.ended.whenComplete(() => _voices.remove(voice)));
    return voice;
  }

  @override
  void release(int sample) {
    if (_open.remove(sample)) {
      unawaited(CueChannel.call<void>('close', sample));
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

final class _ChannelVoice implements SampleVoice {
  _ChannelVoice(this._id, Map<String, Object> play) : ended = _play(play);

  final int _id;

  @override
  final Future<bool> ended;

  static Future<bool> _play(Map<String, Object> play) async =>
      await CueChannel.call<bool>('play', play) ?? false;

  @override
  void stop() => unawaited(CueChannel.call<void>('stop', _id));
}
