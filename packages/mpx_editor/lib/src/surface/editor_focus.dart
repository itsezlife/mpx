import 'package:flutter/widgets.dart';

/// What the editor does with the focus.
abstract final class EditorFocus {
  /// Lets go of a field and its keyboard, or of a button. The keys are still
  /// heard where they were: a scope that has the focus by itself keeps it, or
  /// the editor would not hear its shortcuts any more.
  static void letGo() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus is! FocusScopeNode) focus?.unfocus();
  }
}
