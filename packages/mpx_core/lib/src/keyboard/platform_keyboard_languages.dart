import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/src/keyboard/keyboard_languages.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';

/// The [KeyboardLanguages] of the system the app runs on.
///
/// | Platform | What is told |
/// | --- | --- |
/// | Android | The languages turned on in the keyboard app in use. Of other keyboard apps nothing is read |
/// | iOS | The keyboards of the system's settings; both languages of a keyboard that has two |
/// | macOS | The input sources, each by its first language |
/// | Windows | The keyboard layouts |
/// | web | The browser's languages, the preferred one first. They are **not** keyboards': a browser does not tell those |
/// | Linux | Nothing: the list is empty |
///
/// A change is told as it comes, on Windows with the next key. The system's
/// settings are read again when the app comes back to the front.
///
/// Create one for the app and dispose it with the app. The Flutter binding has
/// to be there first. Android asks for no permission. On iOS the package's
/// privacy manifest declares the reason for reading them, and an app that does
/// has to have a text field.
final class PlatformKeyboardLanguages extends ChangeNotifier
    implements KeyboardLanguages {
  /// Begins to read them.
  PlatformKeyboardLanguages() : this.over(KeyboardSource.ofPlatform());

  /// Reads them from [source]; from nowhere when it is null.
  @visibleForTesting
  PlatformKeyboardLanguages.over(this._source) {
    final source = _source;
    if (source == null) return;
    source.onChange = _read;
    _lifecycle = AppLifecycleListener(onResume: _read);
    _read();
  }

  final KeyboardSource? _source;
  AppLifecycleListener? _lifecycle;
  List<Locale> _value = const [];

  /// The language that leads while the keyboard in use has none.
  Locale? _leader;
  int _asked = 0;
  bool _isDisposed = false;

  @override
  List<Locale> get value => _value;

  void _read() {
    final asked = ++_asked;
    switch (_source?.read()) {
      case final Future<KeyboardReport?> answer:
        // An answer that a later one overtook is of the past.
        unawaited(
          answer.then((report) {
            if (asked == _asked) _take(report);
          }),
        );
      case final KeyboardReport? report:
        _take(report);
    }
  }

  void _take(KeyboardReport? report) {
    if (_isDisposed || report == null) return;
    final languages = report.languages(before: _leader);
    _leader = languages.firstOrNull;
    if (listEquals(languages, _value)) return;
    _value = List.unmodifiable(languages);
    notifyListeners();
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _lifecycle?.dispose();
    _source?.close();
    super.dispose();
  }
}
