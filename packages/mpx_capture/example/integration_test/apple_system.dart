import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// What a test on iOS and macOS makes the system do.
abstract final class AppleSystem {
  /// Posts [name] in the app, as the system does.
  static void post(String name) => using((arena) {
    final text = _text(nullptr, name.toNativeUtf8(allocator: arena), _utf8);
    _post(_center(), text, nullptr, nullptr, 1);
    _release(text);
  });

  static const int _utf8 = 0x08000100;

  static final DynamicLibrary _library = DynamicLibrary.process();
  static final _text = _library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Uint32),
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int)
      >('CFStringCreateWithCString');
  static final _center = _library
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'CFNotificationCenterGetLocalCenter',
      );
  static final _post = _library
      .lookupFunction<
        Void Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Uint8,
        ),
        void Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          int,
        )
      >('CFNotificationCenterPostNotification');
  static final _release = _library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('CFRelease');
}

/// A device of a Mac that is only there for a test, in this process alone, and
/// can be taken away as a headset is. It has no microphone.
final class ExtraDevice {
  ExtraDevice._(this._number);

  /// Adds the device.
  factory ExtraDevice.add() => using((arena) {
    final setup =
        '''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>uid</key><string>$id</string>
<key>name</key><string>$id</string>
<key>private</key><integer>1</integer>
</dict></plist>'''
            .toNativeUtf8(allocator: arena);
    final data = _data(nullptr, setup.cast(), setup.length);
    final description = _plist(nullptr, data, 0, nullptr, nullptr);
    final number = arena<Uint32>();
    final status = _create(description, number);
    AppleSystem._release(description);
    AppleSystem._release(data);
    if (status != 0) throw StateError('no extra device: $status');
    return ExtraDevice._(number.value);
  });

  /// The system's id for it.
  static const String id = 'dev.mpx.extra-device';

  final int _number;
  bool _isGone = false;

  /// Takes the device away. Idempotent.
  void remove() {
    if (_isGone) return;
    _isGone = true;
    final status = _destroy(_number);
    if (status != 0) throw StateError('the device stays: $status');
  }

  static final DynamicLibrary _audio = DynamicLibrary.open(
    '/System/Library/Frameworks/CoreAudio.framework/CoreAudio',
  );
  static final _create = _audio
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Uint32>),
        int Function(Pointer<Void>, Pointer<Uint32>)
      >('AudioHardwareCreateAggregateDevice');
  static final _destroy = _audio
      .lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'AudioHardwareDestroyAggregateDevice',
      );
  static final _data = AppleSystem._library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, Long),
        Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int)
      >('CFDataCreate');
  static final _plist = AppleSystem._library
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
}
