import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a host takes the core and nothing else with it', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final dependencies = pubspec
        .split(RegExp(r'^dependencies:$', multiLine: true))[1]
        .split(RegExp(r'^\w', multiLine: true))
        .first;
    final names = RegExp(
      r'^  (\w+):',
      multiLine: true,
    ).allMatches(dependencies).map((match) => match[1]);
    expect(names, {'flutter', 'flutter_test', 'meta', 'mpx_core'});
  });

  test("the native side leaves the app's audio session alone", () {
    final sources = [
      for (final folder in ['darwin', 'ios', 'macos', 'android', 'native'])
        if (Directory(folder) case final folder when folder.existsSync())
          for (final file in folder.listSync(recursive: true))
            if (file is File &&
                RegExp(r'\.(swift|m|mm|h|kt|java|c|cpp)$').hasMatch(file.path))
              file,
    ];
    expect(sources, isNotEmpty);
    final calls = RegExp(
      'setCategory|setActive|setMode|setPreferred|overrideOutputAudioPort|'
      'requestAudioFocus|setCommunicationDevice',
    );
    for (final file in sources) {
      expect(
        calls.allMatches(file.readAsStringSync()),
        isEmpty,
        reason: file.path,
      );
    }
  });
}
