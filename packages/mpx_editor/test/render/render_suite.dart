/// The tests of `lib/src/render`: each `*_test.dart` beside this file and in
/// `steps` is imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'canvas/adjust_scene_painter_test.dart' as adjust_scene_painter_test;
import 'canvas/canvas_marks_test.dart' as canvas_marks_test;
import 'canvas/crop_view_test.dart' as crop_view_test;
import 'canvas/edit_canvas_controller_test.dart' as edit_canvas_controller_test;
import 'canvas/edit_canvas_test.dart' as edit_canvas_test;
import 'canvas/entities_on_canvas_test.dart' as entities_on_canvas_test;
import 'canvas/entity_text_emoji_test.dart' as entity_text_emoji_test;
import 'canvas/entity_text_field_test.dart' as entity_text_field_test;
import 'canvas/entity_text_parity_test.dart' as entity_text_parity_test;
import 'canvas/paint_on_canvas_test.dart' as paint_on_canvas_test;
import 'canvas/video_on_canvas_test.dart' as video_on_canvas_test;
import 'edit_frame_test.dart' as edit_frame_test;
import 'edit_picture_test.dart' as edit_picture_test;
import 'edit_preview_test.dart' as edit_preview_test;
import 'edit_render_retention_test.dart' as edit_render_retention_test;
import 'edit_render_test.dart' as edit_render_test;
import 'frame_loop_writer_test.dart' as frame_loop_writer_test;
import 'geometry_golden_test.dart' as geometry_golden_test;
import 'loop_budget_test.dart' as loop_budget_test;
import 'motion_layers_test.dart' as motion_layers_test;
import 'moving_scene_test.dart' as moving_scene_test;
import 'preview_motion_test.dart' as preview_motion_test;
import 'render_content_test.dart' as render_content_test;
import 'steps/cutout_step_test.dart' as cutout_step_test;
import 'steps/enhance_step_test.dart' as enhance_step_test;
import 'steps/entities_step_test.dart' as entities_step_test;
import 'steps/paint_layers_test.dart' as paint_layers_test;
import 'steps/paint_step_test.dart' as paint_step_test;
import 'steps/pass_transparency_test.dart' as pass_transparency_test;
import 'steps/regional_blur_step_test.dart' as regional_blur_step_test;
import 'steps/sharpen_step_test.dart' as sharpen_step_test;
import 'steps/skin_step_test.dart' as skin_step_test;
import 'steps/tone_step_test.dart' as tone_step_test;
import 'still_budget_test.dart' as still_budget_test;
import 'video_preview_test.dart' as video_preview_test;

void main() {
  group('adjust_scene_painter_test', adjust_scene_painter_test.main);
  group('canvas_marks_test', canvas_marks_test.main);
  group('crop_view_test', crop_view_test.main);
  group('edit_canvas_controller_test', edit_canvas_controller_test.main);
  group('edit_canvas_test', edit_canvas_test.main);
  group('entities_on_canvas_test', entities_on_canvas_test.main);
  group('entity_text_emoji_test', entity_text_emoji_test.main);
  group('entity_text_field_test', entity_text_field_test.main);
  group('entity_text_parity_test', entity_text_parity_test.main);
  group('paint_on_canvas_test', paint_on_canvas_test.main);
  group('video_on_canvas_test', video_on_canvas_test.main);
  group('edit_frame_test', edit_frame_test.main);
  group('edit_picture_test', edit_picture_test.main);
  group('edit_preview_test', edit_preview_test.main);
  group('edit_render_retention_test', edit_render_retention_test.main);
  group('edit_render_test', edit_render_test.main);
  group('frame_loop_writer_test', frame_loop_writer_test.main);
  group('geometry_golden_test', geometry_golden_test.main);
  group('loop_budget_test', loop_budget_test.main);
  group('motion_layers_test', motion_layers_test.main);
  group('moving_scene_test', moving_scene_test.main);
  group('preview_motion_test', preview_motion_test.main);
  group('render_content_test', render_content_test.main);
  group('cutout_step_test', cutout_step_test.main);
  group('enhance_step_test', enhance_step_test.main);
  group('entities_step_test', entities_step_test.main);
  group('paint_layers_test', paint_layers_test.main);
  group('paint_step_test', paint_step_test.main);
  group('pass_transparency_test', pass_transparency_test.main);
  group('regional_blur_step_test', regional_blur_step_test.main);
  group('sharpen_step_test', sharpen_step_test.main);
  group('skin_step_test', skin_step_test.main);
  group('tone_step_test', tone_step_test.main);
  group('still_budget_test', still_budget_test.main);
  group('video_preview_test', video_preview_test.main);
}
