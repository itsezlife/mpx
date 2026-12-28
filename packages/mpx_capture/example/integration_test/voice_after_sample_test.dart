import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_opus/mpx_opus.dart';

/// A voice recorded after a sample sounded, as after the sound of a control,
/// under one arbiter with the platform's own hands.
///
/// In a file of its own: on a simulator whose Mac does not answer for its
/// microphone, the session of a recording never comes on once anything has
/// sounded. Pass `--dart-define=MICROPHONE=silent` to open no microphone, only
/// the session.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const isSilent = String.fromEnvironment('MICROPHONE') == 'silent';
  final hasSamples =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  for (final sounds in [false, true]) {
    test(
      'a voice after a sample ${sounds ? 'sounded' : 'was loaded'}',
      skip: !hasSamples,
      () async {
        const hand = PlatformCaptureHand(isSilent: isSilent);
        if (await hand.access() != MicrophonePermission.granted) {
          return markTestSkipped('No access to the microphone.');
        }
        final directory = Directory.systemTemp.createTempSync('mpx_voice_it_');
        addTearDown(() => directory.deleteSync(recursive: true));
        final tick = File('${directory.path}/tick.wav')
          ..writeAsBytesSync(_silentWav(const Duration(milliseconds: 50)));
        final arbiter = PolicySoundArbiter(
          policy: SoundPolicies.ios,
          hands: AppleSoundHands(),
        );
        addTearDown(arbiter.dispose);
        final player = PolicySamplePlayer(
          arbiter: arbiter,
          hands: PlatformSampleHands.forPlatform()!,
          policy: SamplePolicies.ios,
        );
        addTearDown(player.dispose);
        final source = SampleSource.file(tick.path);
        await player.load(source);
        if (sounds) {
          player.play(source, volume: 0);
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        int? given;
        final watch = Stopwatch()..start();
        final recording =
            CodecVoiceRecorder(
              hand: hand,
              codec: LibopusCodec(),
              arbiter: arbiter,
              policy: VoiceRecordPolicy.ios,
            ).start(
              outputPath: '${directory.path}/voice.ogg',
              // Called once the session is given, before the microphone opens.
              opensAfter: () async => given = watch.elapsedMilliseconds,
            );
        while (recording.state.value.phase == VoiceRecordingPhase.starting &&
            watch.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        debugPrint(
          'VOICE after a sample: ${recording.state.value.phase.name} after '
          '${watch.elapsedMilliseconds} ms, the session given after $given ms',
        );
        expect(recording.state.value.phase, VoiceRecordingPhase.recording);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final output = await recording.stop();
        expect(output.duration.inMilliseconds, greaterThan(200));
      },
    );
  }
}

/// Sixteen bits, one channel, 48000 samples a second.
Uint8List _silentWav(Duration length) {
  final size = length.inMilliseconds * 48 * 2;
  final bytes = ByteData(44 + size);
  void text(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      bytes.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  void number(int at, int value) => bytes.setUint32(at, value, Endian.little);

  text(0, 'RIFF');
  number(4, 36 + size);
  text(8, 'WAVEfmt ');
  number(16, 16);
  // PCM, one channel.
  number(20, 1 | 1 << 16);
  number(24, 48000);
  number(28, 48000 * 2);
  // Two bytes a frame, sixteen bits a sample.
  number(32, 2 | 16 << 16);
  text(36, 'data');
  number(40, size);
  return bytes.buffer.asUint8List();
}
