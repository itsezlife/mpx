import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// Every excerpt of a chosen quality is an export: what one leaves behind adds
/// up while the user tries the steps.
void main() {
  group('an export on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    test('lets go of its files when it is done', () async {
      await swift.run([
        'released',
        'example/assets/late_no_edit_list.mp4',
        swift.file('held_exports').path,
      ]);
    });
  });
}
