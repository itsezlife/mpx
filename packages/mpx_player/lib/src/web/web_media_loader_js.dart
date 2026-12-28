import 'dart:js_interop';
import 'dart:typed_data';

import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/source/player_source.dart';
import 'package:web/web.dart' as web;

/// Brings a [PlayerSource] to where an element can load it.
final class WebMediaLoader$JS {
  /// Creates a loader that fetches through [_bytes].
  WebMediaLoader$JS(this._bytes) : _codec = null, _decodes = false;

  /// Creates one that has [_codec] decode every file first.
  WebMediaLoader$JS.decoding(this._bytes, this._codec) : _decodes = true;

  final IBytesResolver _bytes;
  final OggOpusCodec? _codec;
  final bool _decodes;

  static final web.HTMLMediaElement _asked =
      web.document.createElement('audio') as web.HTMLMediaElement;

  /// Whether this browser may play a [mimeType] file.
  static bool plays(String mimeType) => _asked.canPlayType(mimeType) != '';

  /// The first of [sources] that can be played, or null.
  PlayerSource? choose(List<PlayerSource> sources) =>
      sources.where((source) => _decodes || plays(source.mimeType)).firstOrNull;

  /// The URL an element loads [source] from by itself, or null when it has to
  /// be fetched.
  String? directUrlOf(PlayerSource source) =>
      _decodes || (source.request.headers?.isNotEmpty ?? false)
      ? null
      : source.request.url.toString();

  /// Fetches [source] whole and gives it a URL of the page, which
  /// [release] ends.
  Future<String> fetch(PlayerSource source, {CancelToken? cancel}) async {
    final request = source.request;
    final bytes = await _bytes.resolve(
      BytesRequest(
        url: request.url.toString(),
        headers: request.headers,
        cacheKey: request.cacheKey,
        quota: request.quota,
        cancelToken: cancel,
      ),
    );
    return web.URL.createObjectURL(
      _decodes
          ? await _decode(bytes, cancel)
          : web.Blob(
              [bytes.toJS].toJS,
              web.BlobPropertyBag(type: source.mimeType),
            ),
    );
  }

  /// How much sound is decoded at a time.
  static const int _part = OggOpusCodec.sampleRate * 10;

  /// The sound of [file] as a WAV file. The browser keeps its parts, so they
  /// are never together in the memory of the page.
  Future<web.Blob> _decode(Uint8List file, CancelToken? cancel) async {
    final codec = _codec;
    if (codec == null) throw const OggOpusFailed(OggOpusFailed.unavailable);
    final decoder = await codec.openDecoder(file);
    try {
      final parts = <JSAny>[];
      var length = 0;
      while (!(cancel?.isCancelled ?? false)) {
        final samples = await decoder.read(_part);
        if (samples.isEmpty) break;
        final part = Int16List(samples.length);
        for (var i = 0; i < samples.length; i++) {
          part[i] = (samples[i] * 32768).round().clamp(-32768, 32767);
        }
        length += part.lengthInBytes;
        parts.add(web.Blob([part.toJS].toJS));
      }
      final head = _wavHead(channels: decoder.channels, length: length);
      return web.Blob(
        [head.toJS, ...parts].toJS,
        web.BlobPropertyBag(type: 'audio/wav'),
      );
    } finally {
      await decoder.close();
    }
  }

  /// The head of a WAV file with [length] bytes of 16-bit samples.
  static Uint8List _wavHead({required int channels, required int length}) {
    const rate = OggOpusCodec.sampleRate;
    final frame = channels * 2;
    final head = ByteData(44)
      ..setUint32(0, 0x52494646) // RIFF
      ..setUint32(4, 36 + length, Endian.little)
      ..setUint32(8, 0x57415645) // WAVE
      ..setUint32(12, 0x666D7420) // fmt
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, channels, Endian.little)
      ..setUint32(24, rate, Endian.little)
      ..setUint32(28, rate * frame, Endian.little)
      ..setUint16(32, frame, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(36, 0x64617461) // data
      ..setUint32(40, length, Endian.little);
    return head.buffer.asUint8List();
  }

  /// Lets go of what [fetch] made.
  void release(String url) => web.URL.revokeObjectURL(url);
}
