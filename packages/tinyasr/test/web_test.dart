/// Every test that needs a browser, run as one with
/// `dart test --platform chrome test/web_test.dart`.
@TestOn('browser')
library;

import 'package:test/test.dart';

import 'web/tinyasr_library_web_test.dart' as library_web_test;
import 'web/tinyasr_recognizer_web_test.dart' as recognizer_web_test;

void main() {
  group('web/tinyasr_library_web_test.dart', library_web_test.main);
  group('web/tinyasr_recognizer_web_test.dart', recognizer_web_test.main);
}
