/// Every test that needs a browser, run as one with
/// `flutter test --platform chrome test/web_test.dart`: models in the
/// browser's Cache Storage.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';

import 'web/speech_model_storage_browser_test.dart'
    as speech_model_storage_browser_test;

void main() {
  group(
    'speech_model_storage_browser_test',
    speech_model_storage_browser_test.main,
  );
}
