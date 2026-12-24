/// The tests of `lib/src/entities`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'entities_behaviour_table_test.dart' as entities_behaviour_table_test;
import 'entities_commands_test.dart' as entities_commands_test;
import 'entities_gestures_test.dart' as entities_gestures_test;
import 'entity_inline_entry_test.dart' as entity_inline_entry_test;
import 'entity_paste_test.dart' as entity_paste_test;
import 'entity_text_test.dart' as entity_text_test;

void main() {
  group('entities_behaviour_table_test', entities_behaviour_table_test.main);
  group('entities_commands_test', entities_commands_test.main);
  group('entities_gestures_test', entities_gestures_test.main);
  group('entity_inline_entry_test', entity_inline_entry_test.main);
  group('entity_paste_test', entity_paste_test.main);
  group('entity_text_test', entity_text_test.main);
}
