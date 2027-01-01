import 'dart:math';
import 'dart:typed_data';

import 'package:mpx_core/src/speech/clip_file.dart';
import 'package:mpx_core/src/speech/clip_sounds.dart';

/// A [ClipSounds] that finds one sound in every file with a byte in it.
final class FakeClipSounds implements ClipSounds {
  /// Creates an adapter that reads [samples], interleaved.
  FakeClipSounds({
    Float32List? samples,
    this.sampleRate = 48000,
    this.channels = 1,
    this.mimeTypes = const {'video/mp4'},
  }) : samples = samples ?? Float32List(9600);

  /// The sound of every file.
  final Float32List samples;

  /// Its rate.
  final int sampleRate;

  /// Its channels.
  final int channels;

  /// The files it reads.
  final Set<String> mimeTypes;

  /// How many sounds are open.
  int openSounds = 0;

  @override
  bool supports(String mimeType) => mimeTypes.contains(mimeType);

  @override
  Future<ClipSound> open(ClipFile file, {required String mimeType}) async {
    if (!supports(mimeType)) {
      throw const ClipSoundFailed(ClipSoundFailed.unsupported);
    }
    if ((await file.read()).isEmpty) {
      throw const ClipSoundFailed(ClipSoundFailed.unreadable);
    }
    openSounds++;
    return _FakeClipSound(this);
  }
}

final class _FakeClipSound implements ClipSound {
  _FakeClipSound(this._owner);

  final FakeClipSounds _owner;
  int _at = 0;
  bool _isClosed = false;

  @override
  int get sampleRate => _owner.sampleRate;

  @override
  int get channels => _owner.channels;

  @override
  Duration get duration => Duration(
    microseconds:
        _owner.samples.length *
        Duration.microsecondsPerSecond ~/
        (channels * sampleRate),
  );

  @override
  Future<Float32List> read(int count) async {
    if (_isClosed) throw StateError('The sound is closed.');
    final end = min(_at + count * channels, _owner.samples.length);
    final piece = _owner.samples.sublist(_at, end);
    _at = end;
    return piece;
  }

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    _owner.openSounds--;
  }
}
