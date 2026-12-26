import 'dart:typed_data';

import 'package:mpx_core/src/audio/native_sound_file.dart';
import 'package:mpx_core/src/sound/device/plain_sound_files_vm.dart'
    if (dart.library.js_interop) 'package:mpx_core/src/sound/device/plain_sound_files_js.dart'
    as environment_specific;

/// Reads the plain formats of music, WAV, MP3 and FLAC, for a player whose
/// sound is made off Dart: the desktop has no system player for them.
///
/// It comes with the sound device layer and is there where that is. A file is
/// read whole, and a FLAC or WAV of any size, rate and number of channels comes
/// out at 48 kHz with one channel or two.
final class PlainSoundFiles implements NativeSoundFiles {
  /// Creates the reader; it holds nothing.
  const PlainSoundFiles();

  /// Whether the app has it: on Windows and Linux, and on a Mac whose build
  /// asks for the sound device layer.
  static bool get isAvailable => environment_specific.$hasPlainSoundFiles;

  /// Fails with a [FormatException] for bytes that are no such file, and with
  /// an [UnsupportedError] where it is not [isAvailable].
  @override
  NativeSoundFile openNative(Uint8List file) =>
      environment_specific.$openPlainSoundFile(file);
}
