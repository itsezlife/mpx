import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../integration_test/pcm_path_suite.dart';

/// The PCM path measured on this Mac without building the app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!Platform.isMacOS) {
    test('the PCM path', () {}, skip: 'built for iOS and macOS');
    return;
  }
  PcmPathSuite.run();
}
