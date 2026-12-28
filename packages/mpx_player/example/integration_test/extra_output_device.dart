import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// An output device of a Mac that is only there for a test: this process alone
/// sees it, it plays through the system's default one, and it can be taken
/// away as a headset is.
final class ExtraOutputDevice {
  ExtraOutputDevice._(this._id);

  /// Adds the device.
  factory ExtraOutputDevice.add() => using((arena) {
    final setup =
        '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>uid</key><string>$uid</string>
<key>name</key><string>$uid</string>
<key>private</key><integer>1</integer>
<key>subdevices</key><array>
<dict><key>uid</key><string>${_defaultUid(arena)}</string></dict>
</array>
</dict></plist>'''
            .toNativeUtf8(allocator: arena);
    final data = _data(nullptr, setup.cast(), setup.length);
    final description = _plist(nullptr, data, 0, nullptr, nullptr);
    final id = arena<Uint32>();
    final status = _create(description, id);
    _release(description);
    _release(data);
    if (status != 0) throw StateError('no extra device: $status');
    return ExtraOutputDevice._(id.value);
  });

  /// The system's id for it.
  static const String uid = 'dev.mpx.extra-output';

  /// The core's sound device layer's id for it: the bytes of [uid] in hex.
  static final String layerId = [
    for (final byte in utf8.encode(uid)) byte.toRadixString(16).padLeft(2, '0'),
  ].join();

  final int _id;

  /// Whether this process plays into the device.
  bool get isRunning => using((arena) {
    final address = arena<Uint32>(3);
    address[0] = _code('goin');
    address[1] = _code('glob');
    final running = arena<Uint32>();
    final length = arena<Uint32>()..value = 4;
    final status = _read(_id, address, 0, nullptr, length, running.cast());
    if (status != 0) throw StateError('the device says nothing: $status');
    return running.value != 0;
  });

  /// Takes the device away.
  void remove() {
    final status = _destroy(_id);
    if (status != 0) throw StateError('the device stays: $status');
  }

  static const int _utf8 = 0x08000100;

  static int _code(String text) =>
      text.codeUnits.fold(0, (code, unit) => code << 8 | unit);

  static String _defaultUid(Arena arena) {
    int read(int object, String what, Pointer<Void> into, int size) {
      final address = arena<Uint32>(3);
      address[0] = _code(what);
      address[1] = _code('glob');
      final length = arena<Uint32>()..value = size;
      return _read(object, address, 0, nullptr, length, into);
    }

    final device = arena<Uint32>();
    final name = arena<Pointer<Void>>();
    if (read(1, 'dOut', device.cast(), 4) != 0 ||
        read(device.value, 'uid ', name.cast(), 8) != 0) {
      throw StateError('no default output');
    }
    final text = arena<Uint8>(512);
    _text(name.value, text.cast(), 512, _utf8);
    _release(name.value);
    return text.cast<Utf8>().toDartString();
  }

  static final DynamicLibrary _audio = DynamicLibrary.open(
    '/System/Library/Frameworks/CoreAudio.framework/CoreAudio',
  );
  static final DynamicLibrary _foundation = DynamicLibrary.open(
    '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
  );

  static final _read = _audio
      .lookupFunction<
        Int32 Function(
          Uint32,
          Pointer<Uint32>,
          Uint32,
          Pointer<Void>,
          Pointer<Uint32>,
          Pointer<Void>,
        ),
        int Function(
          int,
          Pointer<Uint32>,
          int,
          Pointer<Void>,
          Pointer<Uint32>,
          Pointer<Void>,
        )
      >('AudioObjectGetPropertyData');
  static final _create = _audio
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Uint32>),
        int Function(Pointer<Void>, Pointer<Uint32>)
      >('AudioHardwareCreateAggregateDevice');
  static final _destroy = _audio
      .lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'AudioHardwareDestroyAggregateDevice',
      );
  static final _data = _foundation
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, Long),
        Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int)
      >('CFDataCreate');
  static final _plist = _foundation
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          UnsignedLong,
          Pointer<Void>,
          Pointer<Void>,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Void>,
          int,
          Pointer<Void>,
          Pointer<Void>,
        )
      >('CFPropertyListCreateWithData');
  static final _text = _foundation
      .lookupFunction<
        Uint8 Function(Pointer<Void>, Pointer<Char>, Long, Uint32),
        int Function(Pointer<Void>, Pointer<Char>, int, int)
      >('CFStringGetCString');
  static final _release = _foundation
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('CFRelease');
}
