@TestOn('vm')
library;

import 'package:code_assets/code_assets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../hook/build.dart' as hook;

void main() {
  test('only iOS and macOS get the PCM path', () async {
    for (final os in [OS.android, OS.linux, OS.windows]) {
      await testCodeBuildHook(
        mainMethod: hook.main,
        targetOS: os,
        targetArchitecture: Architecture.arm64,
        check: (input, output) => expect(output.assets.code, isEmpty),
      );
    }
  });
}
