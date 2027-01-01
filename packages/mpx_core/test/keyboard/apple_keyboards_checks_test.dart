import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// The native side of the keyboards on macOS, asking the Mac it runs on.
void main() {
  group('the keyboards of this Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    test('have languages, and the one in use is among them', () async {
      expect(await swift.run(['keyboards']), isNull);
    });
  });
}
