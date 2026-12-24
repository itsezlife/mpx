/// The tests of `lib/src/skin`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'cutout_panel_test.dart' as cutout_panel_test;
import 'editor_glyphs_test.dart' as editor_glyphs_test;
import 'editor_labels_test.dart' as editor_labels_test;
import 'media_editor_test.dart' as media_editor_test;
import 'skin_bars_test.dart' as skin_bars_test;
import 'skin_colour_test.dart' as skin_colour_test;
import 'skin_crop_test.dart' as skin_crop_test;

void main() {
  group('cutout_panel_test', cutout_panel_test.main);
  group('editor_glyphs_test', editor_glyphs_test.main);
  group('editor_labels_test', editor_labels_test.main);
  group('media_editor_test', media_editor_test.main);
  group('skin_bars_test', skin_bars_test.main);
  group('skin_colour_test', skin_colour_test.main);
  group('skin_crop_test', skin_crop_test.main);
}
