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

  test('Android takes its vibrate permission and no other', () {
    final manifest = File(
      'android/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final names = RegExp(
      '<uses-permission android:name="([^"]+)"',
    ).allMatches(manifest).map((match) => match[1]);
    expect(names, ['android.permission.VIBRATE']);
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
    for (final language in ['.swift', '.kt']) {
      expect(sources.where((file) => file.path.endsWith(language)), isNotEmpty);
    }
    final calls = RegExp(
      'setCategory|setActive|setMode|setPreferred|overrideOutputAudioPort|'
      'requestAudioFocus|AudioFocusRequest|setCommunicationDevice|'
      'clearCommunicationDevice|startBluetoothSco|isSpeakerphoneOn|'
      r'setRingerMode|ringerMode = |setStreamVolume|adjust\w*Volume|'
      r'\.mode = ',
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
