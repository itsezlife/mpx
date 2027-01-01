import 'dart:io';

import 'package:test/test.dart';
import 'package:tinyasr/tinyasr.dart';

void main() {
  test('holding gives what its body gives, and passes on what it throws', () {
    expect(TinyasrCpu.holding({0}, () => 42), 42);
    expect(TinyasrCpu.holding({}, () => 42), 42);
    expect(
      () => TinyasrCpu.holding({0}, () => throw const FormatException()),
      throwsFormatException,
    );
  });

  test(
    'a thread is held to the cores and let go after',
    () {
      final before = TinyasrCpu.allowed;
      final one = before.first;
      expect(TinyasrCpu.holding({one}, () => TinyasrCpu.allowed), {one});
      expect(TinyasrCpu.allowed, before);
      // Cores that are not there: it runs, held to nothing.
      expect(TinyasrCpu.holding({1000}, () => TinyasrCpu.allowed), before);
    },
    skip: TinyasrCpu.canHold ? null : 'no such call on this system',
  );

  test(
    'elsewhere it says that it cannot',
    () {
      expect(TinyasrCpu.canHold, isFalse);
      expect(TinyasrCpu.allowed, isEmpty);
      expect(TinyasrCpu.capacities, isEmpty);
    },
    skip: Platform.isLinux || Platform.isAndroid ? 'it can here' : null,
  );
}
