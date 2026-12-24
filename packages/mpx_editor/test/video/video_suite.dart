/// The tests of `lib/src/video`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'video_behaviour_table_test.dart' as video_behaviour_table_test;
import 'video_cover_motion_test.dart' as video_cover_motion_test;
import 'video_edit_controller_test.dart' as video_edit_controller_test;
import 'video_quality_preview_test.dart' as video_quality_preview_test;
import 'video_timeline_test.dart' as video_timeline_test;

void main() {
  group('video_behaviour_table_test', video_behaviour_table_test.main);
  group('video_cover_motion_test', video_cover_motion_test.main);
  group('video_edit_controller_test', video_edit_controller_test.main);
  group('video_quality_preview_test', video_quality_preview_test.main);
  group('video_timeline_test', video_timeline_test.main);
}
