/// The tests of `lib/src/entities`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'entities_behaviour_table_test.dart' as entities_behaviour_table_test;
import 'entities_commands_test.dart' as entities_commands_test;
import 'entities_gestures_test.dart' as entities_gestures_test;

void main() {
  group('entities_behaviour_table_test', entities_behaviour_table_test.main);
  group('entities_commands_test', entities_commands_test.main);
  group('entities_gestures_test', entities_gestures_test.main);
}
