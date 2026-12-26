import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';
import 'package:mpx_player/src/testing/fake_native_sound_files.dart';

/// The files of the platforms with a native path.
FakeNativeSoundFiles $createFakeNativeSoundFiles() =>
    const FakeNativeSoundFiles$VM();

/// The [FakeNativeSoundFiles] over the PCM path.
final class FakeNativeSoundFiles$VM implements FakeNativeSoundFiles {
  /// Creates the files.
  const FakeNativeSoundFiles$VM();

  @override
  NativeSoundFile openNative(Uint8List file) => file.isEmpty
      ? throw const OggOpusFailed(OggOpusFailed.unreadable)
      : PcmPlayer.drawn(Float32List.sublistView(file));

  @override
  NativeSoundFile? openStreamed(NativeSoundBytes bytes) {
    final read =
        Pointer<
              NativeFunction<
                Int64 Function(Pointer<Void>, Int64, Pointer<Uint8>, Int64)
              >
            >.fromAddress(bytes.read)
            .asFunction<
              int Function(Pointer<Void>, int, Pointer<Uint8>, int)
            >();
    return using((arena) {
      final byte = arena<Uint8>();
      for (final at in [0, bytes.length - 1]) {
        switch (read(Pointer.fromAddress(bytes.user), at, byte, 1)) {
          case NativeSoundBytes.waits:
            return null;
          case < 1:
            throw const OggOpusFailed(OggOpusFailed.unreadable);
        }
      }
      return PcmPlayer.bare(bytes);
    });
  }
}
