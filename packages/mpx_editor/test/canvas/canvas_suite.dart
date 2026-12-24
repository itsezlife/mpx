/// The tests of `lib/src/canvas`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'canvas_view_test.dart' as canvas_view_test;

void main() {
  group('canvas_view_test', canvas_view_test.main);
}
