import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The arbiter's hands in `mpx_core` alone touch the platform's sound.
void main() {
  test('no source here asks for the focus or sets the session', () {
    final calls = RegExp(
      'AVAudioSession|AudioFocusRequest|requestAudioFocus|abandonAudioFocus|'
      'OnAudioFocusChangeListener|AUDIO_BECOMING_NOISY|'
      r'setCommunicationDevice|setAudioAttributes\([^)]*true',
      caseSensitive: false,
    );
    final sources =
        [
          for (final folder in [
            'lib',
            'pigeons',
            'android/src',
            'darwin',
            'native',
          ])
            ...Directory(folder).listSync(recursive: true).whereType<File>(),
        ].where(
          (file) =>
              RegExp(r'\.(dart|kt|java|swift|m|h|c)$').hasMatch(file.path),
        );
    expect(sources, isNotEmpty);
    expect([
      for (final file in sources)
        for (final (line, text) in file.readAsLinesSync().indexed)
          if (calls.hasMatch(text)) '${file.path}:${line + 1}: ${text.trim()}',
    ], isEmpty);
  });
}
