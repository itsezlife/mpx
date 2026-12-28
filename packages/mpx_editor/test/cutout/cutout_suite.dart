/// The tests of `lib/src/cutout`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'cutout_behaviour_table_test.dart' as cutout_behaviour_table_test;
import 'cutout_contour_test.dart' as cutout_contour_test;
import 'cutout_controller_test.dart' as cutout_controller_test;

void main() {
  group('cutout_behaviour_table_test', cutout_behaviour_table_test.main);
  group('cutout_contour_test', cutout_contour_test.main);
  group('cutout_controller_test', cutout_controller_test.main);
}
