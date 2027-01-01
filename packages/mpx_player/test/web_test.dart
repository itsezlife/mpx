/// Every test that needs a browser, run as one with
/// `CHROME_EXECUTABLE=$PWD/tool/chrome.sh flutter test --platform chrome
/// test/web_test.dart`: the elements of a page, its media
/// session and its decoder. They are apart from
/// `unit_test.dart` because they import the browser's API, which does not
/// compile for the Dart VM.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'clip/web_clip_sounds_browser_test.dart' as web_clip_sounds_browser_test;
import 'web/web_now_playing_browser_test.dart' as web_now_playing_browser_test;
import 'web/web_player_backend_browser_test.dart'
    as web_player_backend_browser_test;
import 'web/web_player_picture_browser_test.dart'
    as web_player_picture_browser_test;
import 'web/web_shared_player_browser_test.dart'
    as web_shared_player_browser_test;

void main() {
  group('web_clip_sounds_browser_test', web_clip_sounds_browser_test.main);
  group('web_now_playing_browser_test', web_now_playing_browser_test.main);
  group(
    'web_player_backend_browser_test',
    web_player_backend_browser_test.main,
  );
  group(
    'web_player_picture_browser_test',
    web_player_picture_browser_test.main,
  );
  group('web_shared_player_browser_test', web_shared_player_browser_test.main);
}
