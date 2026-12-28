@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// The native side of the microphone on iOS and macOS. No microphone is
/// opened, so nobody is asked for one.
void main() {
  group('the microphone, on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    for (final (name, check) in [
      ('is open once something is heard, and gives 20 ms at a time', 'opens'),
      ('gives what it still holds before it is closed, once', 'closes'),
      ('that goes away is told once, and is free', 'lost'),
      ('that does not start is a failure', 'refused'),
      ('closed or lost before it was heard never opened', 'never heard'),
      ('of any rate is heard at 48000', 'rates'),
      ('keeps what is not read yet, and never waits', 'ring'),
      ('made of silence takes its time and can go away', 'silent'),
    ]) {
      test(name, () => swift.run(['microphone $check']));
    }
  });
}
