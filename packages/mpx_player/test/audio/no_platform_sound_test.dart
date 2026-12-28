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
          for (final folder in ['lib', 'pigeons', 'android/src', 'darwin'])
            ...Directory(folder).listSync(recursive: true).whereType<File>(),
        ].where(
          (file) => RegExp(r'\.(dart|kt|java|swift|m|h)$').hasMatch(file.path),
        );
    expect(sources, isNotEmpty);
    expect([
      for (final file in sources)
        for (final (line, text) in file.readAsLinesSync().indexed)
          if (calls.hasMatch(text)) '${file.path}:${line + 1}: ${text.trim()}',
    ], isEmpty);
  });

  test('the PCM path reads the latency from the session and no more', () {
    final sources = Directory('native/pcm/src')
        .listSync()
        .whereType<File>()
        .map((file) => file.readAsStringSync())
        .where((text) => text.contains('AVAudioSession'));
    expect(sources, hasLength(1));
    expect(
      RegExp(
        r'sel_registerName\(\s*"([^"]+)"',
      ).allMatches(sources.single).map((match) => match[1]),
      ['sharedInstance', 'outputLatency'],
    );
  });
}
