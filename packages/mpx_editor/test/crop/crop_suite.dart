/// The tests of `lib/src/crop`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'crop_behaviour_table_test.dart' as crop_behaviour_table_test;

void main() {
  group('crop behaviour table', crop_behaviour_table_test.main);
}
