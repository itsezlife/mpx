import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// A video whose sound begins before its picture, through the compositor that
/// exports and plays edited videos: black for as long as there is no picture.
void main() {
  group('a picture that begins late, on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    for (final (first, start, rate) in [
      (0, 0, 30),
      (50, 0, 30),
      (80, 20, 30),
      (500, 0, 30),
      (500, 200, 30),
      (500, 700, 30),
      // Thinned out: the frames follow a beat of their own.
      (500, 0, 10),
    ]) {
      test('at $first ms, read from $start ms at $rate a second', () async {
        final refused = await swift.run([
          'lead',
          ...['$first', '$start', '$rate', swift.file('').path],
        ]);
        expect(refused, isNull);
      });
    }

    for (final (first, cut) in [(0, 0), (0, 210), (50, 0), (500, 300)]) {
      test('at $first ms, cut at $cut ms: the frame at a time', () async {
        final refused = await swift.run([
          'frame',
          ...['$first', '$cut', swift.file('').path],
        ]);
        expect(refused, isNull);
      });
    }

    test('plays, and is black again back at the start', () async {
      expect(await swift.run(['play', '500', swift.file('').path]), isNull);
    });
  });
}
