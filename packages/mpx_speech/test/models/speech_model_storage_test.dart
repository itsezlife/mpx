import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_speech/mpx_speech.dart';
import 'package:mpx_speech/testing.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('mpx_speech'));
  tearDown(() => directory.deleteSync(recursive: true));

  group('in a directory', () {
    SpeechModelStorageContract.run(() {
      final place = p.join(directory.path, 'models');
      return () => SpeechModelStorage(place);
    });

    test('what a crash left goes, and nothing of others', () async {
      final one = 'a' * 64;
      final two = 'b' * 64;
      void write(String name) =>
          File(p.join(directory.path, name)).writeAsStringSync('x');
      // Unpacked but not recorded; recorded but deleted; half written.
      [
        '$one.model',
        '$two.json',
        '$one.model.new',
        'choices.json.new',
      ].forEach(write);
      // Not of this storage.
      ['notes.model', 'photo.jpg', '$one.model.bak'].forEach(write);
      Directory(p.join(directory.path, '$two.part')).createSync();

      final contents = await SpeechModelStorage(directory.path).open();

      expect(contents.records, isEmpty);
      expect(
        directory.listSync().map((file) => p.basename(file.path)).toSet(),
        {'notes.model', 'photo.jpg', '$one.model.bak', '$two.part'},
      );
    });
  });

  group('in memory', () {
    SpeechModelStorageContract.run(() {
      final storage = FakeSpeechModelStorage();
      return () => storage;
    }, unpacks: false);
  });
}
