@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// The native side of the samples on iOS and macOS, over players that write
/// down what is asked of them and from which thread. No device is opened.
void main() {
  group('the samples, on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    for (final (name, check) in [
      ('prepares a player ahead and works off the main thread', 'prepared'),
      ('prepares nothing where that would silence another app', 'not prepared'),
      ('V-46: two plays are two voices, and a player is used again', 'voices'),
      ('a file it cannot read is not open', 'broken'),
      ('a player that does not start is no sound', 'refused'),
      ('a stopped voice ends once, also one that waits to start', 'stopped'),
      ('a closed sample is not played, and what sounds goes on', 'closed'),
      ('A-22: an interruption ends every voice', 'interrupted'),
      (
        'B-52: a lost sound service ends every voice, and no player of '
            'before is used after',
        'lost',
      ),
      (
        'V-06: every voice stands before the arbiter turns the session off',
        'released',
      ),
      ('nothing sounds once the engine is gone', 'detached'),
    ]) {
      test(name, () => swift.run([check]));
    }
  });
}
