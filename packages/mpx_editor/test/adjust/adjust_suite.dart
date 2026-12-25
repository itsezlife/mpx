/// The tests of `lib/src/adjust`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'adjust_behaviour_table_test.dart' as adjust_behaviour_table_test;
import 'adjust_canvas_test.dart' as adjust_canvas_test;
import 'adjust_controller_test.dart' as adjust_controller_test;
import 'adjust_slider_test.dart' as adjust_slider_test;

void main() {
  group('adjust_behaviour_table_test', adjust_behaviour_table_test.main);
  group('adjust_canvas_test', adjust_canvas_test.main);
  group('adjust_controller_test', adjust_controller_test.main);
  group('adjust_slider_test', adjust_slider_test.main);
}
