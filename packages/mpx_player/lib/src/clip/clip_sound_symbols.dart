// The header documents the functions.
// ignore_for_file: public_member_api_docs

/// FFI bindings of the sound of a clip
/// (`native/clip_sound/include/mpx_clip_sound.h`).
///
/// `hook/build.dart` builds the code asset under this library's URI, for every
/// system but Linux.
@DefaultAsset('package:mpx_player/src/clip/clip_sound_symbols.dart')
library;

import 'dart:ffi';

/// The opaque `mpx_clip_sound`.
final class ClipSoundHandle extends Opaque {}

/// `mpx_clip_sound_info`.
final class ClipSoundInfoStruct extends Struct {
  @Int64()
  external int duration;
  @Int32()
  external int sampleRate;
  @Int32()
  external int channels;
  @Int32()
  external int error;
  @Int32()
  external int detail;
}

/// `MPX_CLIP_SOUND_*`.
abstract final class ClipSoundNumber {
  static const int unsupported = -1;
  static const int noSound = -2;
  static const int unreadable = -3;
}

@Native<Int32 Function()>(symbol: 'mpx_clip_sound_is_available')
external int clipSoundIsAvailable();

@Native<
  Pointer<ClipSoundHandle> Function(
    Pointer<Uint8>,
    Pointer<Uint8>,
    Int64,
    Int64,
    Pointer<ClipSoundInfoStruct>,
  )
>(symbol: 'mpx_clip_sound_open')
external Pointer<ClipSoundHandle> clipSoundOpen(
  Pointer<Uint8> path,
  Pointer<Uint8> mimeType,
  int start,
  int before,
  Pointer<ClipSoundInfoStruct> info,
);

@Native<Int64 Function(Pointer<ClipSoundHandle>, Pointer<Float>, Int64)>(
  symbol: 'mpx_clip_sound_read',
)
external int clipSoundRead(
  Pointer<ClipSoundHandle> sound,
  Pointer<Float> samples,
  int count,
);

@Native<Int32 Function(Pointer<ClipSoundHandle>)>(
  symbol: 'mpx_clip_sound_detail',
)
external int clipSoundDetail(Pointer<ClipSoundHandle> sound);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_clip_sound_close')
external void clipSoundClose(Pointer<Void> sound);
