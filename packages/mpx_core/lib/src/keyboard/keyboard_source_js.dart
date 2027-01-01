import 'package:mpx_core/src/keyboard/browser_keyboard_source.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';

/// A browser tells its own languages.
KeyboardSource? $keyboardSource() => BrowserKeyboardSource();
