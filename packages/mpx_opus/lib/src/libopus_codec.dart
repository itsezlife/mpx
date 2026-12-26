import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/src/binding/opus_files.dart';
import 'package:mpx_opus/src/libopus_web_files.dart';

/// The [OggOpusCodec] over libopus: a native library the package's build hook
/// makes, and on the web the same library as WASM. It keeps nothing: one serves the whole app, and more do no harm.
///
/// It writes one page a second unless its settings say otherwise, and decodes
/// or encodes more than a moment of sound on another isolate.
///
/// [waveformOf], [crop] and [join] work on another isolate, whatever the size.
/// A crop holds up to 100 ms more than is heard: what a decoder needs before
/// the cut, and the rest of the packet at its end.
///
/// On the web a worker does all of the work. It starts at the first call and
/// stays with the page; when the browser cannot load it, a call fails with
/// [OggOpusFailed.codec] and the next one tries again. [isAvailable] is false
/// where the library was not built and in a browser without WASM.
final class LibopusCodec implements OggOpusCodec, NativeSoundStreams {
  /// Creates the codec. [web] says where a web page gets it from.
  LibopusCodec({LibopusWebFiles web = const LibopusWebFiles()})
    : _files = $opusFiles(web);

  /// The codec as it is where there is no library, for tests of what a host
  /// does then.
  @visibleForTesting
  LibopusCodec.unavailable() : _files = null;

  final OpusFiles? _files;

  OpusFiles get _library =>
      _files ?? (throw const OggOpusFailed(OggOpusFailed.unavailable));

  @override
  bool get isAvailable => _files != null;

  @override
  Future<OggOpusEncoder> startEncoder(OggOpusSettings settings) async =>
      _library.startEncoder(settings);

  @override
  Future<OggOpusDecoder> openDecoder(Uint8List file) async =>
      _library.openDecoder(file);

  @override
  NativeSoundFile openNative(Uint8List file) => _library.openNative(file);

  @override
  NativeSoundFile? openStreamed(NativeSoundBytes bytes) =>
      _library.openStreamed(bytes);

  @override
  Future<AudioWaveform> waveformOf(
    Uint8List file, {
    int length = AudioWaveform.standardLength,
  }) async => _library.waveformOf(file, length: length);

  @override
  Future<Uint8List> crop(
    Uint8List file, {
    required int start,
    required int end,
  }) async => _library.crop(file, start: start, end: end);

  @override
  Future<Uint8List> join(List<Uint8List> files) async {
    final library = _library;
    if (files.isEmpty) {
      throw ArgumentError.value(files, 'files', 'Nothing to join.');
    }
    return library.join(files);
  }
}
