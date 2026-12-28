import 'package:flutter_test/flutter_test.dart';

import '../../support/swift_checks.dart';

/// The native side of the sensors on iOS, over a device that writes down what
/// is asked of it.
void main() {
  group('the sensors at the ear, on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    for (final (name, check) in [
      ('asks the device for what changes only', 'changes'),
      ('tells the distance of now, then each change', 'near'),
      ('tells the motion in the units and the frame of the seam', 'motion'),
      ('P-40: closed, it gives everything back and is silent', 'closed'),
    ]) {
      test(name, () async => expect(await swift.run(['ear', check]), isNull));
    }
  });
}
