/// The tests of `lib/src/skin`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'draw_actions_test.dart' as draw_actions_test;
import 'draw_panel_test.dart' as draw_panel_test;
import 'editor_labels_test.dart' as editor_labels_test;
import 'editor_menu_test.dart' as editor_menu_test;
import 'media_editor_test.dart' as media_editor_test;

void main() {
  group('draw_actions_test', draw_actions_test.main);
  group('draw_panel_test', draw_panel_test.main);
  group('editor_labels_test', editor_labels_test.main);
  group('editor_menu_test', editor_menu_test.main);
  group('media_editor_test', media_editor_test.main);
}
