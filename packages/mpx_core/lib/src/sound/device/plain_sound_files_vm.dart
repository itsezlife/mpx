import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/src/audio/native_sound_file.dart';
import 'package:mpx_core/src/sound/device/device_symbols.dart';

/// Whether the device layer's library, which has the decoders, is there.
bool get $hasPlainSoundFiles {
  if (Platform.isAndroid || Platform.isIOS) return false;
  try {
    return soundLibraryAbiVersion() == soundAbiVersion;
    // The one sign of a target no library was bundled for.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return false;
  }
}

/// Opens a copy of [file].
NativeSoundFile $openPlainSoundFile(Uint8List file) {
  if (!$hasPlainSoundFiles) {
    throw UnsupportedError('This app has no sound device layer');
  }
  return using((arena) {
    final bytes = arena<Uint8>(file.isEmpty ? 1 : file.length);
    bytes.asTypedList(file.length).setAll(0, file);
    final channels = arena<Int32>();
    final length = arena<Int64>();
    final user = soundFileOpen(bytes, file.length, channels, length);
    if (user == nullptr) {
      throw const FormatException('Not a WAV, MP3 or FLAC file');
    }
    return NativeSoundFile(
      user: user.address,
      read:
          Native.addressOf<
                NativeFunction<
                  Int64 Function(Pointer<Void>, Pointer<Float>, Int64)
                >
              >(soundFileNext)
              .address,
      seek:
          Native.addressOf<
                NativeFunction<Int32 Function(Pointer<Void>, Int64)>
              >(soundFileSeek)
              .address,
      close: Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(
        soundFileClose,
      ).address,
      channels: channels.value,
      length: length.value,
    );
  });
}
