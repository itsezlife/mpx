// The header documents the functions.
// ignore_for_file: public_member_api_docs

/// FFI bindings of the device layer
/// (`native/device/include/mpx_sound_device.h`).
///
/// `hook/build.dart` builds the code asset under this library's URI. None is a
/// leaf call: the layer calls back, and [soundLayerDestroy] waits.
@DefaultAsset('package:mpx_core/src/sound/device/device_symbols.dart')
library;

import 'dart:ffi';

/// The opaque `mpx_sound_layer`.
final class SoundLayerHandle extends Opaque {}

/// `mpx_sound_post_fn`: the type of `NativeApi.postCObject`.
typedef SoundPostNative = Int8 Function(Int64, Pointer<Dart_CObject>);

/// `mpx_sound_read_fn`.
typedef SoundReadNative =
    Int32 Function(Pointer<Void> user, Pointer<Float> out, Int32 frames);

/// `MPX_SOUND_ABI_VERSION`: what these bindings are written for.
const int soundAbiVersion = 4;

/// `MPX_SOUND_ID_SIZE`.
const int soundIdSize = 520;

/// `MPX_SOUND_NAME_SIZE`.
const int soundNameSize = 256;

/// `MPX_SOUND_EVENT_*`.
abstract final class SoundLayerEvent {
  static const int answer = 1;
  static const int outputLost = 2;
  static const int outputMoved = 3;
  static const int inputLost = 4;
  static const int sourceEnded = 5;
  static const int inputReady = 6;
}

@Native<Int32 Function()>(symbol: 'mpx_sound_abi_version')
external int soundLibraryAbiVersion();

@Native<
  Pointer<SoundLayerHandle> Function(
    Int32,
    Pointer<NativeFunction<SoundPostNative>>,
    Int64,
  )
>(symbol: 'mpx_sound_layer_create')
external Pointer<SoundLayerHandle> soundLayerCreate(
  int backend,
  Pointer<NativeFunction<SoundPostNative>> post,
  int port,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_sound_layer_destroy')
external void soundLayerDestroy(Pointer<Void> layer);

@Native<Int32 Function(Pointer<SoundLayerHandle>)>(
  symbol: 'mpx_sound_output_held',
)
external int soundOutputHeld(Pointer<SoundLayerHandle> layer);

@Native<Int64 Function(Pointer<SoundLayerHandle>, Int32, Pointer<Char>)>(
  symbol: 'mpx_sound_device_open',
)
external int soundDeviceOpen(
  Pointer<SoundLayerHandle> layer,
  int kind,
  Pointer<Char> id,
);

@Native<Int64 Function(Pointer<SoundLayerHandle>, Int32)>(
  symbol: 'mpx_sound_layer_stall',
)
external int soundLayerStall(Pointer<SoundLayerHandle> layer, int milliseconds);

@Native<Int64 Function(Pointer<SoundLayerHandle>, Int32)>(
  symbol: 'mpx_sound_device_close',
)
external int soundDeviceClose(Pointer<SoundLayerHandle> layer, int kind);

@Native<Int64 Function(Pointer<SoundLayerHandle>)>(
  symbol: 'mpx_sound_devices_list',
)
external int soundDevicesList(Pointer<SoundLayerHandle> layer);

@Native<Int64 Function(Pointer<SoundLayerHandle>, Int32)>(
  symbol: 'mpx_sound_device_lose',
)
external int soundDeviceLose(Pointer<SoundLayerHandle> layer, int kind);

@Native<
  Int32 Function(
    Pointer<SoundLayerHandle>,
    Int32,
    Int32,
    Pointer<Char>,
    Pointer<Char>,
  )
>(symbol: 'mpx_sound_device_at')
external int soundDeviceAt(
  Pointer<SoundLayerHandle> layer,
  int kind,
  int index,
  Pointer<Char> id,
  Pointer<Char> name,
);

@Native<
  Int64 Function(Pointer<SoundLayerHandle>, Pointer<Float>, Int64, Int32, Float)
>(symbol: 'mpx_sound_source_play')
external int soundSourcePlay(
  Pointer<SoundLayerHandle> layer,
  Pointer<Float> samples,
  int frames,
  int channels,
  double gain,
);

@Native<
  Int64 Function(
    Pointer<SoundLayerHandle>,
    Pointer<NativeFunction<SoundReadNative>>,
    Pointer<Void>,
    Float,
  )
>(symbol: 'mpx_sound_source_attach')
external int soundSourceAttach(
  Pointer<SoundLayerHandle> layer,
  Pointer<NativeFunction<SoundReadNative>> read,
  Pointer<Void> user,
  double gain,
);

@Native<Void Function(Pointer<SoundLayerHandle>, Int64, Float, Int32, Int32)>(
  symbol: 'mpx_sound_source_gain',
)
external void soundSourceGain(
  Pointer<SoundLayerHandle> layer,
  int source,
  double gain,
  int frames,
  int ends,
);

@Native<Void Function(Pointer<SoundLayerHandle>, Int64)>(
  symbol: 'mpx_sound_source_remove',
)
external void soundSourceRemove(Pointer<SoundLayerHandle> layer, int source);

@Native<Int32 Function(Pointer<SoundLayerHandle>, Pointer<Float>, Int32)>(
  symbol: 'mpx_sound_input_read',
)
external int soundInputRead(
  Pointer<SoundLayerHandle> layer,
  Pointer<Float> out,
  int frames,
);

@Native<Void Function(Pointer<SoundLayerHandle>, Pointer<Float>, Int32)>(
  symbol: 'mpx_sound_layer_mix',
)
external void soundLayerMix(
  Pointer<SoundLayerHandle> layer,
  Pointer<Float> out,
  int frames,
);

@Native<
  Int64 Function(
    Pointer<Uint8>,
    Int64,
    Int64,
    Pointer<Pointer<Float>>,
    Pointer<Int32>,
  )
>(symbol: 'mpx_sound_file_read')
external int soundFileRead(
  Pointer<Uint8> file,
  int size,
  int longest,
  Pointer<Pointer<Float>> samples,
  Pointer<Int32> channels,
);

@Native<Void Function(Pointer<Float>)>(symbol: 'mpx_sound_samples_free')
external void soundSamplesFree(Pointer<Float> samples);

@Native<
  Pointer<Void> Function(Pointer<Uint8>, Int64, Pointer<Int32>, Pointer<Int64>)
>(symbol: 'mpx_sound_file_open')
external Pointer<Void> soundFileOpen(
  Pointer<Uint8> file,
  int size,
  Pointer<Int32> channels,
  Pointer<Int64> length,
);

@Native<Int64 Function(Pointer<Void>, Pointer<Float>, Int64)>(
  symbol: 'mpx_sound_file_next',
)
external int soundFileNext(
  Pointer<Void> file,
  Pointer<Float> samples,
  int count,
);

@Native<Int32 Function(Pointer<Void>, Int64)>(symbol: 'mpx_sound_file_seek')
external int soundFileSeek(Pointer<Void> file, int position);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_sound_file_close')
external void soundFileClose(Pointer<Void> file);
