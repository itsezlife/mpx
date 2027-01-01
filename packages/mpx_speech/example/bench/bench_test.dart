import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech_bench/bench.dart';

/// The same measures on a computer; see the README.
void main() {
  final folder = Platform.environment['SPEECH_BENCH'];

  test(
    'bench',
    () => Bench(folder!, stdout.writeln).run(),
    skip: folder == null ? 'SPEECH_BENCH names no folder' : null,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
