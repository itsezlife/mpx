import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';

export 'package:mpx_opus/src/binding/opus_files_vm.dart'
    if (dart.library.js_interop) 'package:mpx_opus/src/binding/opus_files_js.dart';

/// What a build of the library gives, native or web.
abstract interface class OpusFiles {
  /// Starts a new file.
  OggOpusEncoder startEncoder(OggOpusSettings settings);

  /// Opens a file.
  OggOpusDecoder openDecoder(Uint8List file);
}
