import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

/// The steps a record session tells of as it starts, by what this device says
/// of its access and its cameras. Nobody is asked and nothing is recorded: a
/// made-up answer stands in for the person's, a made-up camera and silence for
/// what they allow.
///
/// Worth a run with access and one without. On Android, with the app installed
/// before the test:
/// `adb shell pm grant dev.mpx.capture.mpx_capture_example <permission>`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late _Hand hand;
  late _Rounds rounds;
  late CaptureRecordSession session;
  late List<RecordPhase> phases;
  final policy = switch (defaultTargetPlatform) {
    TargetPlatform.android => RecordSessionPolicy.android,
    TargetPlatform.iOS => RecordSessionPolicy.ios,
    _ => RecordSessionPolicy.desktop,
  };

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mpx_start_it_');
    hand = _Hand();
    rounds = _Rounds();
    final arbiter = FakeSoundArbiter();
    final host = RecordSessionHost();
    var files = 0;
    session = CaptureRecordSession(
      voice: CodecVoiceRecorder(
        hand: hand,
        codec: LibopusCodec(),
        arbiter: arbiter,
        policy: VoiceRecordPolicy.android,
      ),
      round: RoundTakeRecorder(recorder: rounds, arbiter: arbiter),
      store: host.store,
      sender: host.sender,
      rules: host.rules,
      policy: policy,
      createPath: (kind) => '${directory.path}/${files++}.${kind.name}',
    );
    phases = [];
    session.phase.addListener(() => phases.add(session.phase.value));
  });
  tearDown(() async {
    await session.dispose();
    directory.deleteSync(recursive: true);
  });

  for (final kind in RecordKind.values) {
    test('the steps of a ${kind.name}', () async {
      final asks = switch (kind) {
        RecordKind.voice =>
          await hand.access() == MicrophonePermission.undecided,
        RecordKind.round => (await rounds.wouldAsk())!,
      };
      const owner = 'owner';
      session.switchKind(owner, kind);
      phases.clear();
      expect(session.start(owner), isTrue);
      final starts = asks && !policy.startsAfterPrompt
          ? isA<RecordPhase$Idle>()
          : isA<RecordPhase$RecordingHeld>();
      for (var i = 0; i < 500 && !starts.matches(session.phase.value, {}); i++)
        await Future<void>.delayed(const Duration(milliseconds: 10));
      debugPrint('START ${kind.name}, would ask: $asks; $phases');
      expect(session.phase.value, starts);

      final starting = phases.whereType<RecordPhase$Starting>().toList();
      final steps = <RecordStartStep>[];
      for (final RecordPhase$Starting(:step) in starting) {
        if (steps.isEmpty || steps.last != step) steps.add(step);
      }
      expect(steps, [
        RecordStartStep.checking,
        if (asks) RecordStartStep.asking,
        if (!asks || policy.startsAfterPrompt) RecordStartStep.opening,
      ]);
      if (kind == RecordKind.round) {
        // The person is asked for as long as they like: the cameras are known
        // by then. Without a question the made-up camera opens at once.
        if (asks) {
          expect(starting.last.camera, isNotNull);
        }
        final cameras = (await rounds.listCameras())!;
        expect(cameras, isNotEmpty);
        for (final phase in starting) {
          final canSwitch = phase.camera?.canSwitch;
          expect(canSwitch, anyOf(isNull, cameras.length > 1));
        }
      }
      session.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
  }
}

/// How long the made-up person takes to answer.
const _thinks = Duration(milliseconds: 500);

/// This device's access, but no question and silence for the microphone.
final class _Hand implements PcmCaptureHand {
  static const _real = PlatformCaptureHand();
  static const _silent = PlatformCaptureHand(isSilent: true);

  @override
  Future<MicrophonePermission> access() => _real.access();

  @override
  Future<MicrophonePermission> requestAccess() =>
      Future.delayed(_thinks, () => MicrophonePermission.granted);

  @override
  Future<List<MicrophoneDevice>> devices() => _silent.devices();

  @override
  Future<PcmFeed> open({SoundInput input = const SoundInput.system()}) =>
      _silent.open(input: input);
}

/// This device's access and cameras, but no question and no camera opened.
final class _Rounds implements RoundVideoRecorder {
  static const _real = PlatformRoundVideoRecorder();
  final _fake = FakeRoundVideoRecorder();

  @override
  Future<bool?> wouldAsk() => _real.wouldAsk();

  @override
  Future<Set<CameraFacing>?> listCameras() => _real.listCameras();

  @override
  Future<bool> requestPermission() async {
    if (await wouldAsk() ?? false) await Future<void>.delayed(_thinks);
    return true;
  }

  @override
  Future<RoundVideoRecording> start({
    required String outputPath,
    RoundVideoConfig config = const RoundVideoConfig(),
  }) => _fake.start(outputPath: outputPath, config: config);
}
