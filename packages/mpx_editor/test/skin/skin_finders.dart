import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// Finds what is tapped by the word screen readers say: most buttons of the
/// preset look show a sign.
Finder findPress(String label) => find.byWidgetPredicate(
  (widget) => widget is EditorPress && widget.label == label,
  description: 'the button "$label"',
);
