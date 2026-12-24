/// The tests of `lib/src/policy`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'edit_environment_test.dart' as edit_environment_test;
import 'edit_tool_table_test.dart' as edit_tool_table_test;
import 'editor_memory_test.dart' as editor_memory_test;
import 'motion_policy_test.dart' as motion_policy_test;

void main() {
  group('edit_environment_test', edit_environment_test.main);
  group('edit_tool_table_test', edit_tool_table_test.main);
  group('editor_memory_test', editor_memory_test.main);
  group('motion_policy_test', motion_policy_test.main);
}
