/// Every test file of the package, run as one: one compile and one process
/// instead of one per file. A new `*_test.dart` is imported here and its
/// `main` called inside a group of its own; the files share the process, so a
/// test that changes global state restores it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'segmenter/platform_subject_segmenter_test.dart'
    as platform_subject_segmenter_test;
import 'web_compile_test.dart' as web_compile_test;

void main() {
  group(
    'platform_subject_segmenter_test',
    platform_subject_segmenter_test.main,
  );
  group('web_compile_test', web_compile_test.main);
}
