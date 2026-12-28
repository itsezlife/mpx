/// The tests of `lib/src/stroke`: each `*_test.dart` beside this file is
/// imported here and its `main` called in a group of its own.
library;

import 'package:flutter_test/flutter_test.dart';

import 'stroke_outline_test.dart' as stroke_outline_test;
import 'stroke_sampler_test.dart' as stroke_sampler_test;

void main() {
  group('stroke_outline_test', stroke_outline_test.main);
  group('stroke_sampler_test', stroke_sampler_test.main);
}
