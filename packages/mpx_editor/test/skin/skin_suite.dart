/// The tests of `lib/src/skin`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'avatar_test.dart' as avatar_test;
import 'cutout_panel_test.dart' as cutout_panel_test;
import 'draw_actions_test.dart' as draw_actions_test;
import 'draw_panel_test.dart' as draw_panel_test;
import 'editor_glyph_motion_test.dart' as editor_glyph_motion_test;
import 'editor_glyphs_test.dart' as editor_glyphs_test;
import 'editor_labels_test.dart' as editor_labels_test;
import 'editor_look_test.dart' as editor_look_test;
import 'editor_menu_test.dart' as editor_menu_test;
import 'editor_switch_test.dart' as editor_switch_test;
import 'end_slot_test.dart' as end_slot_test;
import 'media_editor_test.dart' as media_editor_test;
import 'skin_bars_test.dart' as skin_bars_test;
import 'skin_colour_test.dart' as skin_colour_test;
import 'skin_column_test.dart' as skin_column_test;
import 'skin_crop_test.dart' as skin_crop_test;
import 'text_entry_test.dart' as text_entry_test;
import 'text_panel_test.dart' as text_panel_test;
import 'video_controls_test.dart' as video_controls_test;
import 'window_backdrop_test.dart' as window_backdrop_test;
import 'window_bar_test.dart' as window_bar_test;
import 'window_draw_test.dart' as window_draw_test;
import 'window_size_test.dart' as window_size_test;
import 'window_skin_test.dart' as window_skin_test;
import 'window_video_test.dart' as window_video_test;

void main() {
  group('avatar_test', avatar_test.main);
  group('cutout_panel_test', cutout_panel_test.main);
  group('draw_actions_test', draw_actions_test.main);
  group('draw_panel_test', draw_panel_test.main);
  group('editor_glyph_motion_test', editor_glyph_motion_test.main);
  group('editor_glyphs_test', editor_glyphs_test.main);
  group('editor_labels_test', editor_labels_test.main);
  group('editor_look_test', editor_look_test.main);
  group('editor_menu_test', editor_menu_test.main);
  group('editor_switch_test', editor_switch_test.main);
  group('end_slot_test', end_slot_test.main);
  group('media_editor_test', media_editor_test.main);
  group('skin_bars_test', skin_bars_test.main);
  group('skin_colour_test', skin_colour_test.main);
  group('skin_column_test', skin_column_test.main);
  group('skin_crop_test', skin_crop_test.main);
  group('text_entry_test', text_entry_test.main);
  group('text_panel_test', text_panel_test.main);
  group('video_controls_test', video_controls_test.main);
  group('window_backdrop_test', window_backdrop_test.main);
  group('window_bar_test', window_bar_test.main);
  group('window_draw_test', window_draw_test.main);
  group('window_size_test', window_size_test.main);
  group('window_skin_test', window_skin_test.main);
  group('window_video_test', window_video_test.main);
}
