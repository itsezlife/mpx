/// The tests of `lib/src/surface`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'editor_press_test.dart' as editor_press_test;
import 'editor_sheet_test.dart' as editor_sheet_test;

void main() {
  group('editor_press_test', editor_press_test.main);
  group('editor_sheet_test', editor_sheet_test.main);
}
