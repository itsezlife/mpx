import 'dart:async';

import 'package:mpx_core/src/keyboard/keyboard_report.dart';
import 'package:mpx_core/src/keyboard/keyboard_source_vm.dart'
    if (dart.library.js_interop) 'package:mpx_core/src/keyboard/keyboard_source_js.dart'
    as environment_specific;

/// Where `PlatformKeyboardLanguages` has its answers from.
///
/// A port: what the answers mean is `KeyboardReport`'s, and when to ask, other
/// than at [onChange], is the reader's.
abstract interface class KeyboardSource {
  /// The one of this platform; null where it has nothing to say.
  static KeyboardSource? ofPlatform() => environment_specific.$keyboardSource();

  /// What the platform says now; null when it gave no answer.
  FutureOr<KeyboardReport?> read();

  /// Calls [listener] when [read] may say something else; null for no longer.
  set onChange(void Function()? listener);

  /// Lets go of the platform. Idempotent.
  void close();
}
