import 'package:flutter/widgets.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';

/// The languages a browser asks pages for, the preferred one first. It tells
/// nothing of keyboards.
final class BrowserKeyboardSource
    with WidgetsBindingObserver
    implements KeyboardSource {
  void Function()? _onChange;

  @override
  KeyboardReport read() {
    final tags = [
      for (final locale in WidgetsBinding.instance.platformDispatcher.locales)
        locale.toLanguageTag(),
    ];
    return KeyboardReport(current: tags.firstOrNull, all: tags);
  }

  @override
  set onChange(void Function()? listener) {
    if (_onChange == null && listener != null) {
      WidgetsBinding.instance.addObserver(this);
    } else if (_onChange != null && listener == null) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _onChange = listener;
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _onChange?.call();

  @override
  void close() => onChange = null;
}
