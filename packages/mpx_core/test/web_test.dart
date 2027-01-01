/// Every test that needs a browser, run as one with
/// `flutter test --platform chrome test/web_test.dart`. They are apart from
/// `unit_test.dart` because they import the browser's API, which does not
/// compile for the Dart VM.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'web/browser_keyboard_source_test.dart' as browser_keyboard_source_test;
import 'web/web_sound_hands_browser_test.dart' as web_sound_hands_browser_test;

void main() {
  group('browser_keyboard_source_test', browser_keyboard_source_test.main);
  group('web_sound_hands_browser_test', web_sound_hands_browser_test.main);
}
