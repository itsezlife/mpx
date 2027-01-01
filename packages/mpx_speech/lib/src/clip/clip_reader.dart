import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/sound/speech_meter.dart';
import 'package:mpx_speech/src/sound/speech_resampler.dart';

/// Opens the sound of clips: Ogg/Opus with the codec of the app, everything
/// else with what the platform decodes.
final class ClipReaders {
  /// Creates it over what there is.
  const ClipReaders({this.codec, this.sounds});

  /// Reads Ogg/Opus.
  final OggOpusCodec? codec;

  /// Reads the rest.
  final ClipSounds? sounds;

  static const Set<String> _oggOpus = {
    'audio/ogg',
    'audio/opus',
    'application/ogg',
  };

  /// Whether the sound of a file of [mimeType] can be had.
  bool supports(String mimeType) {
    final type = _typeOf(mimeType);
    return _isCodecs(type) || (sounds?.supports(type) ?? false);
  }

  /// Opens the sound of [file] at its start, to be read [piece] by piece.
  /// Fails with a [ClipSoundFailed].
  Future<ClipReader> open(
    ClipFile file, {
    required String mimeType,
    required Duration piece,
  }) async {
    final type = _typeOf(mimeType);
    if (_isCodecs(type)) {
      try {
        final decoder = await codec!.openDecoder(await file.read());
        return ClipReader._(_OggOpusSound(decoder), piece);
      } on OggOpusFailed catch (reason) {
        throw ClipSoundFailed(ClipSoundFailed.unreadable, cause: reason);
      }
    }
    if (!supports(type)) {
      throw const ClipSoundFailed(ClipSoundFailed.unsupported);
    }
    return ClipReader._(await sounds!.open(file, mimeType: type), piece);
  }

  bool _isCodecs(String type) =>
      (codec?.isAvailable ?? false) && _oggOpus.contains(type);

  /// Without the parameters, such as the codecs in it.
  static String _typeOf(String mimeType) =>
      mimeType.split(';').first.trim().toLowerCase();
}

/// The sound of one clip, as a recogniser hears it.
///
/// Sound is decoded, made [SpeechSound.sampleRate] and measured off the
/// isolate that asks; in a page, where there is none, a piece at a time.
final class ClipReader {
  ClipReader._(this._sound, this._piece)
    : _resampler = ClipResampler(
        sampleRate: _sound.sampleRate,
        channels: _sound.channels,
      );

  final ClipSound _sound;
  final Duration _piece;
  ClipResampler _resampler;
  SpeechMeter _meter = SpeechMeter();
  Future<void> _reading = Future.value();
  bool _isClosed = false;

  /// How long it is, where the file says so.
  Duration? get duration => _sound.duration;

  /// What is speech in all that was read.
  SpeechMeter get meter => _meter;

  /// The next piece; null at the end, and once it is closed. To be asked again
  /// when it answered. Fails with a [ClipSoundFailed].
  Future<Float32List?> read() {
    final piece = _read();
    _reading = piece.then<void>((_) {}, onError: (_) {});
    return piece;
  }

  Future<Float32List?> _read() async {
    if (_isClosed) return null;
    final Float32List block;
    try {
      block = await _sound.read(
        math.max(
          1,
          _piece.inMicroseconds *
              _sound.sampleRate ~/
              Duration.microsecondsPerSecond,
        ),
      );
    } on OggOpusFailed catch (reason) {
      throw ClipSoundFailed(ClipSoundFailed.unreadable, cause: reason);
    }
    if (block.isEmpty || _isClosed) return null;
    final made = await compute(_make, (
      block: block,
      resampler: _resampler,
      meter: _meter,
    ), debugLabel: 'speech sound');
    _resampler = made.resampler;
    _meter = made.meter;
    return _isClosed ? null : made.block;
  }

  /// Lets the file go, after what is being read.
  Future<void> close() async {
    _isClosed = true;
    await _reading;
    await _sound.close();
  }

  /// Both carry on from piece to piece, so they come back with it.
  static _Work _make(_Work work) {
    final block = work.resampler.add(work.block);
    work.meter.add(block);
    return (block: block, resampler: work.resampler, meter: work.meter);
  }
}

typedef _Work = ({
  Float32List block,
  ClipResampler resampler,
  SpeechMeter meter,
});

/// A file of the codec, read as any other.
final class _OggOpusSound implements ClipSound {
  const _OggOpusSound(this._decoder);

  final OggOpusDecoder _decoder;

  @override
  int get sampleRate => OggOpusCodec.sampleRate;

  @override
  int get channels => _decoder.channels;

  @override
  Duration get duration => Duration(
    microseconds:
        _decoder.length * Duration.microsecondsPerSecond ~/ sampleRate,
  );

  @override
  Future<Float32List> read(int count) => _decoder.read(count);

  @override
  Future<void> close() => _decoder.close();
}
