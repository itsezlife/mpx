import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:mpx_player/src/now_playing/now_playing_command.dart';
import 'package:mpx_player/src/now_playing/now_playing_details.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';
import 'package:mpx_player/src/now_playing/now_playing_surface.dart';
import 'package:mpx_player/src/now_playing/windows/windows_controls_symbols.dart';
import 'package:mpx_player/src/now_playing/windows/windows_now_playing_surface.dart';
import 'package:mpx_player/src/shared/playback_queue.dart';

/// The surface of this device.
WindowsNowPlayingSurface? $windowsNowPlayingSurface() =>
    Platform.isWindows ? WindowsNowPlayingSurface$VM() : null;

/// The [WindowsNowPlayingSurface] over the package's native side.
final class WindowsNowPlayingSurface$VM
    implements WindowsNowPlayingSurface, Finalizable {
  // An app started anew in the same process leaves its last entry behind.
  static final NativeFinalizer _finalizer = NativeFinalizer(
    Native.addressOf(windowsControlsClose),
  );

  // Numbers of the native side, by bit; opening is the window's.
  static const List<NowPlayingControl> _bits = [
    NowPlayingControl.playPause,
    NowPlayingControl.stop,
    NowPlayingControl.previous,
    NowPlayingControl.next,
    NowPlayingControl.seek,
    NowPlayingControl.repeat,
    NowPlayingControl.shuffle,
    NowPlayingControl.speed,
  ];
  static const List<NowPlayingWake> _wakes = [
    NowPlayingWake.app,
    NowPlayingWake.screen,
  ];
  static const List<PlaybackRepeat> _repeats = [
    PlaybackRepeat.off,
    PlaybackRepeat.one,
    PlaybackRepeat.all,
  ];

  @override
  Set<NowPlayingControl> get controls => const {
    ..._bits,
    NowPlayingControl.open,
  };

  RawReceivePort? _port;
  Pointer<WindowsControlsHandle> _entry = nullptr;
  NowPlayingCommandHandler? _onCommand;
  Set<NowPlayingControl> _offered = const {};
  NowPlayingCover? _cover;

  @override
  void attach(NowPlayingCommandHandler onCommand) {
    _onCommand = onCommand;
    final port = _port = RawReceivePort(_heard, 'mpx_player now playing')
      ..keepIsolateAlive = false;
    _entry = windowsControlsOpen(
      NativeApi.postCObject,
      port.sendPort.nativePort,
    );
    if (_entry != nullptr) _finalizer.attach(this, _entry.cast(), detach: this);
  }

  void _heard(int message) {
    final value = message >> 4;
    final command = switch (message & 0xf) {
      0 => const NowPlayingCommand.play(),
      1 => const NowPlayingCommand.pause(),
      2 => const NowPlayingCommand.stop(),
      3 => const NowPlayingCommand.previous(),
      4 => const NowPlayingCommand.next(),
      5 => NowPlayingCommand.seekTo(Duration(microseconds: value)),
      6 => NowPlayingCommand.setRepeat(_repeats[value]),
      7 => NowPlayingCommand.setShuffled(shuffled: value != 0),
      8 => NowPlayingCommand.setSpeed(value / 1e6),
      _ => const NowPlayingCommand.open(),
    };
    // Its button may have gone while it was on its way.
    if (_offered.contains(command.control)) _onCommand?.call(command);
  }

  @override
  void show(NowPlayingState state) {
    if (_entry == nullptr) return;
    final shown = state is NowPlayingState$Shown ? state : null;
    _offered = shown?.controls ?? const {};
    // A picture is large: it goes over once, not with every pause.
    final cover = shown?.details.cover;
    final isOther = cover != _cover;
    _cover = cover;
    using((arena) {
      final struct = arena<WindowsControlsStateStruct>();
      struct.ref
        ..isShown = shown == null ? 0 : 1
        ..wakes = _bitsOf(_wakes, state.wakes)
        ..speed = 1;
      if (isOther) _putCover(cover, struct.ref, arena);
      if (shown != null) {
        final details = shown.details;
        struct.ref
          ..title = _text(details.title, arena)
          ..performer = _text(details.performer, arena)
          ..album = _text(details.album, arena)
          ..isPlaying = shown.status == NowPlayingStatus.playing ? 1 : 0
          ..controls = _bitsOf(_bits, shown.controls)
          ..position = shown.position.inMicroseconds
          ..duration = shown.duration?.inMicroseconds ?? 0
          ..speed = shown.speed
          ..repeat = _repeats.indexOf(shown.repeat)
          ..isShuffled = shown.isShuffled ? 1 : 0;
      }
      windowsControlsShow(_entry, struct);
    });
  }

  static void _putCover(
    NowPlayingCover? cover,
    WindowsControlsStateStruct struct,
    Allocator allocator,
  ) {
    switch (cover) {
      case null:
        struct.coverKind = WindowsCoverNumber.none;
      case NowPlayingCover$Bytes(:final bytes):
        final copy = allocator<Uint8>(bytes.isEmpty ? 1 : bytes.length);
        copy.asTypedList(bytes.length).setAll(0, bytes);
        struct
          ..coverKind = WindowsCoverNumber.bytes
          ..cover = copy
          ..coverLength = bytes.length;
      case NowPlayingCover$File(:final path):
        struct
          ..coverKind = WindowsCoverNumber.file
          ..coverAddress = _text(path, allocator);
      case NowPlayingCover$Uri(:final uri):
        struct
          ..coverKind = WindowsCoverNumber.uri
          ..coverAddress = _text('$uri', allocator);
    }
  }

  static Pointer<Uint16> _text(String? text, Allocator allocator) =>
      text == null ? nullptr : text.toNativeUtf16(allocator: allocator).cast();

  static int _bitsOf<T>(List<T> numbers, Set<T> set) => [
    for (final (index, value) in numbers.indexed)
      if (set.contains(value)) 1 << index,
  ].fold(0, (bits, bit) => bits | bit);

  @override
  void dispose() {
    _onCommand = null;
    _port?.close();
    _port = null;
    if (_entry == nullptr) return;
    _finalizer.detach(this);
    windowsControlsClose(_entry.cast());
    _entry = nullptr;
  }
}
