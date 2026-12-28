/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` goes into the suite of its
/// folder; only a file at the root of `test` is added here. The files share
/// the process, so a test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'adjust/adjust_suite.dart' as adjust;
import 'canvas/canvas_suite.dart' as canvas;
import 'color/color_suite.dart' as color;
import 'crop/crop_suite.dart' as crop;
import 'cutout/cutout_suite.dart' as cutout;
import 'entities/entities_suite.dart' as entities;
import 'package_structure_test.dart' as package_structure_test;
import 'paint/paint_suite.dart' as paint;
import 'policy/policy_suite.dart' as policy;
import 'render/render_suite.dart' as render;
import 'session/session_suite.dart' as session;
import 'shell/shell_suite.dart' as shell;
import 'skin/skin_suite.dart' as skin;
import 'stroke/stroke_suite.dart' as stroke;
import 'surface/surface_suite.dart' as surface;
import 'text/text_suite.dart' as text;
import 'video/video_suite.dart' as video;
import 'web_compile_test.dart' as web_compile_test;

void main() {
  group('adjust', adjust.main);
  group('canvas', canvas.main);
  group('color', color.main);
  group('crop', crop.main);
  group('cutout', cutout.main);
  group('entities', entities.main);
  group('package_structure_test', package_structure_test.main);
  group('paint', paint.main);
  group('policy', policy.main);
  group('render', render.main);
  group('session', session.main);
  group('shell', shell.main);
  group('skin', skin.main);
  group('stroke', stroke.main);
  group('surface', surface.main);
  group('text', text.main);
  group('video', video.main);
  group('web_compile_test', web_compile_test.main);
}
