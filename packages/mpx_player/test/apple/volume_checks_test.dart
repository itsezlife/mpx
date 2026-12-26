import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The way of a volume on iOS and macOS, compiled for the Mac the tests run
/// on.
void main() {
  final skip = () {
    if (!Platform.isMacOS) return 'Swift is checked on a Mac';
    final found = Process.runSync('xcrun', ['--find', 'swiftc']);
    return found.exitCode == 0 ? null : 'no Swift compiler on this machine';
  }();

  group('a volume, on a Mac', skip: skip, () {
    late Directory directory;
    setUpAll(() async {
      directory = Directory.systemTemp.createTempSync('mpx_volume_checks_');
      final done = await Process.run('xcrun', [
        'swiftc',
        ...['-swift-version', '5', '-suppress-warnings'],
        ...['-o', '${directory.path}/checks'],
        'darwin/Classes/MpxVolume.swift',
        'darwin/Tests/main.swift',
      ]);
      if (done.exitCode != 0) throw StateError('swiftc: ${done.stderr}');
    });
    tearDownAll(() => directory.deleteSync(recursive: true));

    for (final (name, check) in [
      ('goes its way while the main thread stands still', 'way'),
      ('is taken over from the level reached', 'taken over'),
    ]) {
      test(name, () async {
        final done = await Process.run('${directory.path}/checks', [check]);
        expect(done.exitCode, 0, reason: '${done.stdout}${done.stderr}');
      });
    }
  });
}
