/// Every test that needs a browser, run as one with
/// `flutter test --platform chrome test/web_test.dart`: the WASM build in its
/// worker.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'web/libopus_codec_browser_test.dart' as libopus_codec_browser_test;

void main() {
  group('libopus_codec_browser_test', libopus_codec_browser_test.main);
}
