/// Every test that needs a browser, run as one with
/// `CHROME_EXECUTABLE=tool/chrome.sh flutter test --platform chrome
/// test/web_test.dart` (the path made absolute). They are apart from
/// `unit_test.dart` because they import the browser's API, which does not
/// compile for the Dart VM.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'web/web_haptic_player_browser_test.dart'
    as web_haptic_player_browser_test;
import 'web/web_sample_hands_browser_test.dart'
    as web_sample_hands_browser_test;

void main() {
  group('web_haptic_player_browser_test', web_haptic_player_browser_test.main);
  group('web_sample_hands_browser_test', web_sample_hands_browser_test.main);
}
