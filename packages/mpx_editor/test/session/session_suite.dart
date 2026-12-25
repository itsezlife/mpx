/// The tests of `lib/src/session`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'session_animation_test.dart' as session_animation_test;
import 'session_cutout_test.dart' as session_cutout_test;
import 'session_finish_test.dart' as session_finish_test;
import 'session_history_test.dart' as session_history_test;
import 'session_motion_test.dart' as session_motion_test;
import 'session_open_test.dart' as session_open_test;
import 'session_playback_test.dart' as session_playback_test;
import 'session_round_test.dart' as session_round_test;
import 'session_table_test.dart' as session_table_test;
import 'session_typefaces_test.dart' as session_typefaces_test;
import 'session_video_test.dart' as session_video_test;

void main() {
  group('session_animation_test', session_animation_test.main);
  group('session_cutout_test', session_cutout_test.main);
  group('session_finish_test', session_finish_test.main);
  group('session_history_test', session_history_test.main);
  group('session_motion_test', session_motion_test.main);
  group('session_open_test', session_open_test.main);
  group('session_playback_test', session_playback_test.main);
  group('session_round_test', session_round_test.main);
  group('session_table_test', session_table_test.main);
  group('session_typefaces_test', session_typefaces_test.main);
  group('session_video_test', session_video_test.main);
}
