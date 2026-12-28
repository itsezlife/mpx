/// Every test that needs a browser, run as one with
/// `CHROME_EXECUTABLE=$PWD/tool/chrome.sh flutter test --platform chrome
/// test/web_test.dart`: the microphone of a page.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'web/web_capture_hand_browser_test.dart'
    as web_capture_hand_browser_test;

void main() {
  group('web_capture_hand_browser_test', web_capture_hand_browser_test.main);
}
