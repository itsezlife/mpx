import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';

/// Files that are nothing but their samples, 32-bit floats of one channel. One
/// on its way opens as an Ogg file does: with its first bytes and its last.
final class BareFiles implements NativeSoundStreams {
  const BareFiles();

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
