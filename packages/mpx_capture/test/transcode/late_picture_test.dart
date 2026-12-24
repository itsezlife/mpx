import 'package:flutter_test/flutter_test.dart';

import '../support/swift_checks.dart';

/// Edited exports of videos whose sound begins before their picture: grey with
/// a flash, and a beep in the silence. Two were muxed without an edit list, so
/// that reordering puts their first frame at 67 ms; the others were shifted by
/// 500 ms (an empty edit) and by 50 ms, which the muxer made 67.
void main() {
  group('a late picture, exported on a Mac', skip: SwiftChecks.skip, () {
    late SwiftChecks swift;
    setUpAll(() async => swift = await SwiftChecks.compile());
    tearDownAll(() => swift.close());

    for (final name in [
      'late_no_edit_list',
      'late_fragmented',
      'late_empty_edit',
      'late_reordered_50',
    ]) {
      for (final (label, start, rate) in [
        ('whole', 0, 59),
        ('trimmed before the picture', 20000, 59),
        ('trimmed after it began', 610000, 59),
        ('thinned out', 0, 12),
      ]) {
        test('$name, $label', () async {
          final output = swift.file('${name}_${start}_$rate.mp4').path;
          await swift.run([
            'late',
            ...['example/assets/$name.mp4', output],
            ...['$start', '1900000', '$rate'],
          ]);
        });
      }
    }
  });
}
