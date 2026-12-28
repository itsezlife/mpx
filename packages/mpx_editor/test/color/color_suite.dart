/// The tests of `lib/src/color`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'color_palette_test.dart' as color_palette_test;
import 'color_picker_test.dart' as color_picker_test;
import 'color_widgets_test.dart' as color_widgets_test;
import 'eyedropper_test.dart' as eyedropper_test;

void main() {
  group('color_palette_test', color_palette_test.main);
  group('color_picker_test', color_picker_test.main);
  group('color_widgets_test', color_widgets_test.main);
  group('eyedropper_test', eyedropper_test.main);
}
