import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/clip/mp4_sound_track.dart';
import 'package:mpx_player/src/clip/platform_clip_sounds.dart';
import 'package:mpx_player/src/web/web_media_loader_js.dart';
import 'package:web/web.dart' as web;

/// Those of this browser.
PlatformClipSounds $platformClipSounds() => PlatformClipSounds$JS();

/// The [PlatformClipSounds] over the browser's own decoder, which gives a sound
/// only whole.
final class PlatformClipSounds$JS implements PlatformClipSounds {
  /// The types it is asked about. What follows one names the sound in an MP4,
  /// which a browser may have the container of without.
  static const Map<String, String> _asked = {
    'video/mp4': 'video/mp4; codecs="mp4a.40.2"',
    'video/quicktime': 'video/mp4; codecs="mp4a.40.2"',
    'video/webm': 'video/webm; codecs="opus"',
    'audio/mp4': 'audio/mp4; codecs="mp4a.40.2"',
    'audio/m4a': 'audio/mp4; codecs="mp4a.40.2"',
    'audio/x-m4a': 'audio/mp4; codecs="mp4a.40.2"',
    'audio/mpeg': 'audio/mpeg',
    'audio/mp3': 'audio/mpeg',
    'audio/flac': 'audio/flac',
    'audio/x-flac': 'audio/flac',
    'audio/wav': 'audio/wav',
    'audio/x-wav': 'audio/wav',
  };

  static final Map<String, bool> _plays = {};

  /// The rate of a file that is no MP4, and what every browser has.
  static const int _rate = 48000;
  static const int _lowestRate = 8000;
  static const int _highestRate = 96000;

  @override
  bool supports(String mimeType) => switch (_asked[mimeType.toLowerCase()]) {
    final asked? => _plays[asked] ??= WebMediaLoader$JS.plays(asked),
    null => false,
  };

  @override
  Future<ClipSound> open(ClipFile file, {required String mimeType}) async {
    if (!supports(mimeType)) {
      throw const ClipSoundFailed(ClipSoundFailed.unsupported);
    }
    try {
      final bytes = await _bytesOf(file);
      int? rate;
      if (Mp4SoundTrack.isMp4(bytes)) {
        final track = Mp4SoundTrack.of(bytes);
        if (track == null) {
          // Without its tracks nothing says that it has no sound.
          throw ClipSoundFailed(
            Mp4SoundTrack.hasTracks(bytes)
                ? ClipSoundFailed.noSound
                : ClipSoundFailed.unreadable,
          );
        }
        rate = track.sampleRate;
      }
      // A context that plays nothing needs no touch of the page. The browser
      // brings what it decodes to the context's rate.
      final context = web.OfflineAudioContext(
        1.toJS,
        1,
        (rate ?? _rate).clamp(_lowestRate, _highestRate),
      );
      return _DecodedClipSound(
        await context.decodeAudioData(bytes.buffer.toJS).toDart,
      );
    } on ClipSoundFailed {
      rethrow;
    } on Object catch (error) {
      throw ClipSoundFailed(ClipSoundFailed.unreadable, cause: error);
    }
  }

  /// The file in a buffer of its own: the decoder takes it from whoever had it.
  static Future<Uint8List> _bytesOf(ClipFile file) async {
    final path = file.path;
    if (path == null) return Uint8List.fromList(await file.read());
    final answer = await web.window.fetch(path.toJS).toDart;
    if (!answer.ok) throw StateError('The page answered ${answer.status}.');
    return (await answer.arrayBuffer().toDart).toDart.asUint8List();
  }
}

/// A sound that is in memory whole.
final class _DecodedClipSound implements ClipSound {
  _DecodedClipSound(web.AudioBuffer this._buffer)
    : sampleRate = _buffer.sampleRate.round(),
      channels = _buffer.numberOfChannels,
      _length = _buffer.length;

  // Null once it is let go.
  web.AudioBuffer? _buffer;
  final int _length;
  int _at = 0;

  @override
  final int sampleRate;

  @override
  final int channels;

  @override
  Duration get duration => Duration(
    microseconds: _length * Duration.microsecondsPerSecond ~/ sampleRate,
  );

  @override
  Future<Float32List> read(int count) async {
    RangeError.checkValueInInterval(count, 1, 1 << 30, 'count');
    final buffer = _buffer;
    if (buffer == null) throw StateError('The sound is closed.');
    final take = math.min(math.min(count, sampleRate), _length - _at);
    final samples = Float32List(take * channels);
    if (take == 0) return samples;
    for (var channel = 0; channel < channels; channel++) {
      final one = Float32List(take).toJS;
      buffer.copyFromChannel(one, channel, _at);
      final from = one.toDart;
      for (var i = 0; i < take; i++) {
        samples[i * channels + channel] = from[i].clamp(-1, 1);
      }
    }
    _at += take;
    return samples;
  }

  @override
  Future<void> close() async => _buffer = null;
}
