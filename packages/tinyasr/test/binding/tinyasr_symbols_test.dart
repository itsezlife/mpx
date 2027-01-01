import 'dart:io';

import 'package:test/test.dart';

import '../../native/tool/check_exports.dart';

void main() {
  test('every function of the two headers is declared, and no other', () {
    final symbols = File(
      'lib/src/binding/tinyasr_symbols.dart',
    ).readAsStringSync();
    final declared = {
      for (final match in RegExp(
        r'^external .*?\b(tiny(?:asr|lid)_\w+)\(',
        multiLine: true,
      ).allMatches(symbols))
        match[1]!,
    };
    // The library has threads of its own; a caller's would need a function of
    // ours in C, as Dart cannot be called from a thread it does not know.
    final left = {'tinyasr_set_parallel_for', 'tinylid_set_parallel_for'};
    expect(
      declared,
      headerFunctions(Directory('native'), 'macos-arm64').difference(left),
    );
  });
}
