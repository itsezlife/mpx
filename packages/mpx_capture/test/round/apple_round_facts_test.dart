@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// What the round recorder says on iOS and macOS before a camera is open.
/// Nobody is asked for anything.
void main() {
  group('the facts of a round, on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    test(
      'a question is due where the answer is open and not in vain',
      () => swift.run(['round asks']),
    );
    test(
      'the cameras are those it would open',
      () => swift.run(['round cameras']),
    );
    test(
      'the picture of the next camera fades in over the last one',
      () => swift.run(['round mixes']),
    );
    test('its first picture is a square', () => swift.run(['round covers']));
  });
}
