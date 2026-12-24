import 'package:flutter/widgets.dart';

/// What the editor does with the focus.
abstract final class EditorFocus {
  /// Lets go of a field and its keyboard, or of a button. The keys are still
  /// heard where they were: a scope that has the focus by itself keeps it, or
  /// the editor would not hear its shortcuts any more.
  static void letGo() {
    switch (FocusManager.instance.primaryFocus) {
      case null || FocusScopeNode():
        break;
      case final focus:
        focus.unfocus();
    }
  }
}
