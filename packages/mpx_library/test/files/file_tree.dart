import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A temporary folder laid out as `FileSourceHarness.walked` asks, removed
/// after the test.
Directory contractTree() {
  final root = Directory.systemTemp.createTempSync('mpx_files');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  for (final folder in ['beta', 'Alpha', '.cache']) {
    Directory('${root.path}/$folder').createSync();
  }
  writeFile(root, 'Alpha/inner.txt', day: 1);
  writeFile(root, '.hidden', day: 9);
  writeFile(root, 'A.txt', day: 1);
  writeFile(root, 'c.txt', day: 2);
  writeFile(root, 'b.txt', day: 3);
  return root;
}

/// Writes a three-byte file at [path] under [root], last changed on [day]
/// of January 2026.
void writeFile(Directory root, String path, {required int day}) =>
    File('${root.path}/$path')
      ..writeAsStringSync('abc')
      ..setLastModifiedSync(DateTime.utc(2026, 1, day));
