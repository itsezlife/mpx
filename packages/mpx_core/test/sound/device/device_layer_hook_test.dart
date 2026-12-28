@TestOn('vm')
library;

import 'package:code_assets/code_assets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../hook/build.dart' as hook;

void main() {
  Future<void> addsNothing(OS os) => testCodeBuildHook(
    mainMethod: hook.main,
    targetOS: os,
    targetArchitecture: Architecture.arm64,
    check: (input, output) {
      expect(output.assets.code, isEmpty);
      expect(output.assets.encodedAssets, isEmpty);
    },
  );

  test('a phone gets nothing', () async {
    await addsNothing(OS.android);
    await addsNothing(OS.iOS);
  });

  test('a Mac gets nothing unless its app asks', () => addsNothing(OS.macOS));
}
