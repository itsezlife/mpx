import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/testing/fake_native_sound_files_js.dart'
    if (dart.library.ffi) 'package:mpx_player/src/testing/fake_native_sound_files_vm.dart'
    as environment_specific;

/// [NativeSoundStreams] without a codec: a file is nothing but its samples,
/// 32-bit floats of one channel. One on its way opens as an Ogg file does, with
/// its first bytes and its last.
///
/// The PCM path reads it, so a player plays it for real. Where there is no such
/// path (Android, the web) it cannot be made or opens nothing.
abstract interface class FakeNativeSoundFiles implements NativeSoundStreams {
  /// Creates the files; they hold nothing.
  factory FakeNativeSoundFiles() =>
      environment_specific.$createFakeNativeSoundFiles();
}
