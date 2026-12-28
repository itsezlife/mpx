import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';

export 'package:mpx_opus/src/binding/opus_files_vm.dart'
    if (dart.library.js_interop) 'package:mpx_opus/src/binding/opus_files_js.dart';

/// What a build of the library gives, native or web.
abstract interface class OpusFiles {
  /// Starts a new file.
  Future<OggOpusEncoder> startEncoder(OggOpusSettings settings);

  /// Opens a file.
  Future<OggOpusDecoder> openDecoder(Uint8List file);

  /// Opens a file for native code to read.
  NativeSoundFile openNative(Uint8List file);

  /// Opens a file for native code to read as its bytes come; null while its
  /// opening waits for some.
  NativeSoundFile? openStreamed(NativeSoundBytes bytes);

  /// The waveform of [file], with [length] peaks.
  Future<AudioWaveform> waveformOf(Uint8List file, {required int length});

  /// The samples of [file] from [start] up to [end].
  Future<Uint8List> crop(
    Uint8List file, {
    required int start,
    required int end,
  });

  /// The sound of [files], one at least, in one stream.
  Future<Uint8List> join(List<Uint8List> files);
}
