/// The tests of `lib/src/text`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'editor_text_root_test.dart' as editor_text_root_test;

void main() {
  group('editor_text_root_test', editor_text_root_test.main);
}
