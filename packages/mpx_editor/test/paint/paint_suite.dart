/// The tests of `lib/src/paint`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'paint_behaviour_table_test.dart' as paint_behaviour_table_test;
import 'paint_gestures_test.dart' as paint_gestures_test;
import 'paint_shapes_test.dart' as paint_shapes_test;

void main() {
  group('paint_behaviour_table_test', paint_behaviour_table_test.main);
  group('paint_gestures_test', paint_gestures_test.main);
  group('paint_shapes_test', paint_shapes_test.main);
}
