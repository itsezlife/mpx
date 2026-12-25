/// The tests of `lib/src/shell`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'cutout_on_surface_test.dart' as cutout_on_surface_test;
import 'edit_entry_row_test.dart' as edit_entry_row_test;
import 'edit_paste_test.dart' as edit_paste_test;
import 'edit_policy_scope_test.dart' as edit_policy_scope_test;
import 'edit_policy_test.dart' as edit_policy_test;
import 'edit_scenario_test.dart' as edit_scenario_test;
import 'edit_shortcut_test.dart' as edit_shortcut_test;
import 'edit_surface_controller_test.dart' as edit_surface_controller_test;
import 'edit_surface_test.dart' as edit_surface_test;
import 'edit_text_panel_test.dart' as edit_text_panel_test;
import 'edit_tool_sets_test.dart' as edit_tool_sets_test;
import 'switch_guard_table_test.dart' as switch_guard_table_test;
import 'switch_interrupt_test.dart' as switch_interrupt_test;
import 'typing_table_test.dart' as typing_table_test;

void main() {
  group('edit_entry_row_test', edit_entry_row_test.main);
  group('cutout_on_surface_test', cutout_on_surface_test.main);
  group('edit_surface_controller_test', edit_surface_controller_test.main);
  group('edit_surface_test', edit_surface_test.main);
  group('edit_paste_test', edit_paste_test.main);
  group('edit_policy_test', edit_policy_test.main);
  group('edit_policy_scope_test', edit_policy_scope_test.main);
  group('edit_scenario_test', edit_scenario_test.main);
  group('edit_shortcut_test', edit_shortcut_test.main);
  group('edit_text_panel_test', edit_text_panel_test.main);
  group('edit_tool_sets_test', edit_tool_sets_test.main);
  group('switch_guard_table_test', switch_guard_table_test.main);
  group('switch_interrupt_test', switch_interrupt_test.main);
  group('typing_table_test', typing_table_test.main);
}
