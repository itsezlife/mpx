@TestOn('vm')
library;

import 'package:code_assets/code_assets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../hook/build.dart' as hook;

void main() {
  test(
    'Android gets nothing of the PCM path',
    () async {
      await testCodeBuildHook(
        mainMethod: hook.main,
        targetOS: OS.android,
        targetArchitecture: Architecture.arm64,
        check: (input, output) => expect(
          [for (final asset in output.assets.code) asset.id],
          ['package:mpx_player/src/clip/clip_sound_symbols.dart'],
        ),
      );
      // It compiles with the NDK, whose tools it asks for first.
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
