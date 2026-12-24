/// The tests of `lib/src/crop`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'crop_behaviour_table_test.dart' as crop_behaviour_table_test;
import 'crop_canvas_test.dart' as crop_canvas_test;
import 'crop_geometry_test.dart' as crop_geometry_test;
import 'crop_gestures_test.dart' as crop_gestures_test;

void main() {
  group('crop_behaviour_table_test', crop_behaviour_table_test.main);
  group('crop_canvas_test', crop_canvas_test.main);
  group('crop_geometry_test', crop_geometry_test.main);
  group('crop_gestures_test', crop_gestures_test.main);
}
