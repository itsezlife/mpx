// The header documents the functions.
// ignore_for_file: public_member_api_docs

/// FFI bindings of the system media transport controls
/// (`native/now_playing/windows/mpx_now_playing.h`).
///
/// `hook/build.dart` builds the code asset under this library's URI, for
/// Windows only.
@DefaultAsset(
  'package:mpx_player/src/now_playing/windows/windows_controls_symbols.dart',
)
library;

import 'dart:ffi';

/// The opaque `mpx_now_playing`.
final class WindowsControlsHandle extends Opaque {}

/// `mpx_now_playing_state`.
final class WindowsControlsStateStruct extends Struct {
  external Pointer<Uint16> title;
  external Pointer<Uint16> performer;
  external Pointer<Uint16> album;
  external Pointer<Uint8> cover;
  external Pointer<Uint16> coverAddress;
  @Int64()
  external int coverLength;
  @Int64()
  external int position;
  @Int64()
  external int duration;
  @Double()
  external double speed;
  @Int32()
  external int coverKind;
  @Int32()
  external int isShown;
  @Int32()
  external int isPlaying;
  @Int32()
  external int controls;
  @Int32()
  external int repeat;
  @Int32()
  external int isShuffled;
  @Int32()
  external int wakes;
}

/// `MPX_NOW_PLAYING_COVER_*`.
abstract final class WindowsCoverNumber {
  static const int kept = 0;
  static const int none = 1;
  static const int bytes = 2;
  static const int file = 3;
  static const int uri = 4;
}

/// `mpx_now_playing_post_fn`: the type of `NativeApi.postCObject`.
typedef WindowsControlsPostNative = Int8 Function(Int64, Pointer<Dart_CObject>);

@Native<
  Pointer<WindowsControlsHandle> Function(
    Pointer<NativeFunction<WindowsControlsPostNative>>,
    Int64,
  )
>(symbol: 'mpx_now_playing_open')
external Pointer<WindowsControlsHandle> windowsControlsOpen(
  Pointer<NativeFunction<WindowsControlsPostNative>> post,
  int port,
);

@Native<
  Void Function(
    Pointer<WindowsControlsHandle>,
    Pointer<WindowsControlsStateStruct>,
  )
>(symbol: 'mpx_now_playing_show')
external void windowsControlsShow(
  Pointer<WindowsControlsHandle> entry,
  Pointer<WindowsControlsStateStruct> state,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'mpx_now_playing_close')
external void windowsControlsClose(Pointer<Void> entry);
