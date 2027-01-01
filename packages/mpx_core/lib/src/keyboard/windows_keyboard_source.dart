import 'package:flutter/services.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';

/// The layouts of Windows.
///
/// Windows tells of another layout only the window that has the focus, which is
/// the engine's. So each key pressed or let go is a reason to look again, and
/// the keys that change the layout are among them. One picked with the mouse
/// takes the focus away for a moment, which the reader notices by itself.
/// Looking costs some microseconds; a timer would look all day.
final class WindowsKeyboardSource implements KeyboardSource {
  /// Creates the source over what `WindowsKeyboards` reports.
  WindowsKeyboardSource(this._report);

  final KeyboardReport Function() _report;
  void Function()? _onChange;

  @override
  KeyboardReport read() => _report();

  @override
  set onChange(void Function()? listener) {
    if (_onChange == null && listener != null) {
      HardwareKeyboard.instance.addHandler(_onKey);
    } else if (_onChange != null && listener == null) {
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
    _onChange = listener;
  }

  /// Which key it is, nobody looks at. It is never taken from the app.
  bool _onKey(KeyEvent event) {
    if (event is! KeyRepeatEvent) _onChange?.call();
    return false;
  }

  @override
  void close() => onChange = null;
}
