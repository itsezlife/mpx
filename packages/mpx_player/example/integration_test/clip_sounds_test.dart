import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';

import '../../test/clip/clip_sound_checks.dart';

/// The sound of a clip through the decoder of the device it runs on. Nothing is
/// heard.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final files = <String, Uint8List>{};
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('clip_sounds_');
    for (final name in ClipSoundChecks.files) {
      final data = await rootBundle.load('assets/clip_sounds/$name');
      final bytes = files[name] = Uint8List.sublistView(data);
      await File('${directory.path}/$name').writeAsBytes(bytes);
    }
  });
  tearDownAll(() => directory.delete(recursive: true));

  final sounds = PlatformClipSounds();

  test('this system has a decoder', () {
    expect(sounds.supports('video/mp4'), isTrue);
  });

  ClipFile lent(String name) =>
      ClipFile(read: () async => files[name]!, path: '${directory.path}/$name');

  ClipSoundChecks.run(
    sounds: sounds,
    clip: lent,
    bytes: (name) => files[name]!,
  );

  test('a file deleted while it is read ends or fails', () async {
    final sound = await sounds.open(
      lent('mark_48000.mp4'),
      mimeType: 'video/mp4',
    );
    expect(await sound.read(4096), isNotEmpty);
    await File('${directory.path}/mark_48000.mp4').delete();
    var count = 0;
    try {
      while (true) {
        final piece = await sound.read(4096);
        if (piece.isEmpty) break;
        count += piece.length;
      }
      expect(count, greaterThan(0));
    } on ClipSoundFailed catch (failed) {
      expect(failed.code, ClipSoundFailed.unreadable);
    }
    await sound.close();
  });
}
