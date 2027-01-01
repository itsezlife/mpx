import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech_bench/bench.dart';
import 'package:mpx_speech_bench/crowd_bench.dart';
import 'package:mpx_speech_bench/live_bench.dart';

/// The same measures on a computer; see the README.
void main() {
  final folder = Platform.environment['SPEECH_BENCH'];

  for (final (name, run) in [
    ('bench', () => Bench(folder!, stdout.writeln).run()),
    ('live', () => LiveBench(folder!, stdout.writeln).run()),
    (
      'crowd',
      () => CrowdBench(
        folder!,
        stdout.writeln,
        only: Platform.environment['CROWD'] ?? '',
        seconds: int.parse(Platform.environment['CROWD_SECONDS'] ?? '120'),
      ).run(),
    ),
  ]) {
    test(
      name,
      run,
      skip: folder == null ? 'SPEECH_BENCH names no folder' : null,
      timeout: const Timeout(Duration(minutes: 20)),
    );
  }
}
