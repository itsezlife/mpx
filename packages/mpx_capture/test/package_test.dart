@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test("the native side sets nothing of the app's sound: that is the "
      "arbiter's", () {
    final sources = [
      for (final folder in ['darwin/Classes', 'android/src/main'])
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File &&
              RegExp(r'\.(swift|m|h|kt|java)$').hasMatch(file.path))
            file,
    ];
    expect(sources, isNotEmpty);
    final calls = RegExp(
      // The session of iOS.
      'setCategory|setActive|setMode|setPreferred(Input|Sample|IO|Output)|'
      'overrideOutputAudioPort|setInput(Gain|DataSource)|'
      // Android: focus, the communication device, the mode.
      r'AudioFocus|(set|clear)CommunicationDevice|BluetoothSco(On)?\b|'
      r'communicationDevice\s*=[^=]|[sS]peakerphoneOn|\bmode\s*=\s*AudioManager',
    );
    for (final file in sources) {
      expect(
        calls.allMatches(file.readAsStringSync()).map((match) => match[0]),
        isEmpty,
        reason: file.path,
      );
    }
  });
}
