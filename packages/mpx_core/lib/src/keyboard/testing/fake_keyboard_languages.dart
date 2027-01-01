import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/keyboard/keyboard_languages.dart';

/// [KeyboardLanguages] of a user a test makes up.
final class FakeKeyboardLanguages extends ChangeNotifier
    implements KeyboardLanguages {
  /// Creates a user who types in [languages], in the first of them now.
  FakeKeyboardLanguages([List<Locale> languages = const []])
    : _value = List.unmodifiable(languages.toSet());

  List<Locale> _value;

  /// Whether [dispose] ran.
  bool isDisposed = false;

  @override
  List<Locale> get value => _value;

  /// The user changes their keyboards to those of [languages].
  void install(List<Locale> languages) {
    final next = languages.toSet().toList(growable: false);
    if (isDisposed || listEquals(next, _value)) return;
    _value = List.unmodifiable(next);
    notifyListeners();
  }

  /// The user goes over to the keyboard of [language].
  void switchTo(Locale language) => install([language, ..._value]);

  @override
  void dispose() {
    if (isDisposed) return;
    isDisposed = true;
    super.dispose();
  }
}
