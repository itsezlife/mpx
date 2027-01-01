import 'dart:ui';

import 'package:flutter/foundation.dart';

/// The languages a user types in, as the system's keyboards tell them: to
/// search in, to check the spelling in, to guess what else they understand.
///
/// ## Contract
///
/// - The language of the keyboard in use is first, the others follow in the
///   order of the system's settings. Each is there once; `en-US` and `en-GB`
///   are two.
/// - While the keyboard in use has no language (emoji, the system's dictation)
///   or nothing is typed into, the last one that had goes on being first.
/// - Empty until the platform answered, and where it cannot say. Then a caller
///   takes the app's own language.
/// - Listeners are told of a change only, never of the same again.
/// - After [dispose] nothing is told. The last value can still be read.
///
/// Languages are all there is: not which keyboards they are of, nor anything
/// typed. What is here stays on the device: the systems that allow an app to
/// read it do so for what the app shows, and iOS forbids sending it, or
/// anything made from it, elsewhere.
///
/// `KeyboardLanguagesContract` (in `testing.dart`) holds every implementation
/// to this.
abstract interface class KeyboardLanguages
    implements ValueListenable<List<Locale>> {
  /// Reads nothing more. Idempotent.
  void dispose();
}
