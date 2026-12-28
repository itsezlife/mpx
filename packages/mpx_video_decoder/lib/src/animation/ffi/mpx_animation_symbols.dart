// The C ABI of native/include/mpx_animation.h, bound by hand as mpx_video is.
// The asset id of these `@Native`s is this file's library URI, which is the
// name hook/build.dart registers the library under. The names mirror the
// header one to one and are documented there.
// ignore_for_file: public_member_api_docs
import 'dart:ffi';

/// The numbers of `mpx_animation.h`. A test compares them with the header.
abstract final class MpxAnimationAbi {
  static const expectedVersion = 1;

  static const ok = 0;
  static const invalidArgument = -1;
  static const outOfOrder = -2;
  static const internal = -3;

  static const maxEdge = 2048;
  static const maxFrames = 1000;
  static const maxFrameRate = 240;

  static const look = -1;
  static const bestQuality = 4;
  static const worstQuality = 63;
}

@Native<Uint32 Function()>(isLeaf: true, symbol: 'mpx_animation_abi_version')
external int mpxAnimationAbiVersion();

@Native<
  Int32 Function(Uint32, Uint32, Uint32, Uint32, Uint32, Pointer<Pointer<Void>>)
>(symbol: 'mpx_animation_open')
external int mpxAnimationOpen(
  int width,
  int height,
  int frameRate,
  int frameCount,
  int threads,
  Pointer<Pointer<Void>> outHandle,
);

@Native<Int32 Function(Pointer<Void>, Int32)>(symbol: 'mpx_animation_begin')
external int mpxAnimationBegin(Pointer<Void> handle, int quality);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint8>)>(
  symbol: 'mpx_animation_add',
)
external int mpxAnimationAdd(Pointer<Void> handle, Pointer<Uint8> rgba);

@Native<Size Function(Pointer<Void>)>(symbol: 'mpx_animation_bytes')
external int mpxAnimationBytes(Pointer<Void> handle);

@Native<Uint32 Function(Pointer<Void>)>(symbol: 'mpx_animation_ready')
external int mpxAnimationReady(Pointer<Void> handle);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'mpx_animation_end')
external int mpxAnimationEnd(Pointer<Void> handle);

@Native<
  Int32 Function(
    Pointer<Void>,
    Uint32,
    Uint32,
    Pointer<Pointer<Uint8>>,
    Pointer<Size>,
    Pointer<Uint32>,
  )
>(symbol: 'mpx_animation_packet')
external int mpxAnimationPacket(
  Pointer<Void> handle,
  int frame,
  int alpha,
  Pointer<Pointer<Uint8>> outData,
  Pointer<Size> outSize,
  Pointer<Uint32> outIsKey,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_animation_free')
external void mpxAnimationFree(Pointer<Void> handle);
