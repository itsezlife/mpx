import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';

/// The keyboard layouts of Windows, by their languages: a few calls into
/// `user32.dll` and `kernel32.dll`, which every process there has.
final class WindowsKeyboards {
  /// Binds the calls. Throws an [ArgumentError] anywhere but on Windows.
  WindowsKeyboards()
    : this._(
        DynamicLibrary.open('user32.dll'),
        DynamicLibrary.open('kernel32.dll'),
      );

  WindowsKeyboards._(DynamicLibrary user32, DynamicLibrary kernel32)
    : _foregroundWindow = user32
          .lookupFunction<IntPtr Function(), int Function()>(
            'GetForegroundWindow',
          ),
      _threadOf = user32
          .lookupFunction<
            Uint32 Function(IntPtr, Pointer<Uint32>),
            int Function(int, Pointer<Uint32>)
          >('GetWindowThreadProcessId'),
      _layoutOf = user32
          .lookupFunction<IntPtr Function(Uint32), int Function(int)>(
            'GetKeyboardLayout',
          ),
      _layouts = user32
          .lookupFunction<
            Int32 Function(Int32, Pointer<IntPtr>),
            int Function(int, Pointer<IntPtr>)
          >('GetKeyboardLayoutList'),
      _processId = kernel32.lookupFunction<Uint32 Function(), int Function()>(
        'GetCurrentProcessId',
      ),
      _nameOf = kernel32
          .lookupFunction<
            Int32 Function(Uint32, Pointer<Utf16>, Int32, Uint32),
            int Function(int, Pointer<Utf16>, int, int)
          >('LCIDToLocaleName');

  /// `LOCALE_NAME_MAX_LENGTH`, the closing zero included.
  static const int _longestName = 85;

  final int Function() _foregroundWindow;
  final int Function(int window, Pointer<Uint32> process) _threadOf;
  final int Function(int thread) _layoutOf;
  final int Function(int capacity, Pointer<IntPtr> layouts) _layouts;
  final int Function() _processId;
  final int Function(int id, Pointer<Utf16> name, int capacity, int flags)
  _nameOf;

  /// The languages of the layout in use and of all that are installed.
  KeyboardReport report() => using((arena) {
    final name = arena<Uint16>(_longestName).cast<Utf16>();
    final count = _layouts(0, nullptr);
    final layouts = arena<IntPtr>(count + 1);
    final copied = _layouts(count, layouts);
    return KeyboardReport(
      current: _language(_layoutOf(_typingThread(arena)), name),
      all: [for (var i = 0; i < copied; i++) ?_language(layouts[i], name)],
    );
  });

  /// The thread of this app's window in front. Each thread has a layout of its
  /// own, and Dart need not run on that of the window. Zero, which is the
  /// calling one and has the layout a new window gets, when another app is in
  /// front.
  int _typingThread(Arena arena) {
    final window = _foregroundWindow();
    if (window == 0) return 0;
    final process = arena<Uint32>();
    final thread = _threadOf(window, process);
    return process.value == _processId() ? thread : 0;
  }

  /// A layout's low word is its language; the rest says which layout it is, and
  /// is not read.
  String? _language(int layout, Pointer<Utf16> name) {
    final length = _nameOf(layout & 0xFFFF, name, _longestName, 0);
    return length > 1 ? name.toDartString(length: length - 1) : null;
  }
}
