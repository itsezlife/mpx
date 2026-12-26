import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

import 'apple_system.dart';

/// The hand of Android, iOS and macOS, and the voice recorder over it with the
/// real codec, against their contracts. Nobody is asked for the microphone:
/// where access is not granted yet, silence stands in for it. Pass
/// `--dart-define=MICROPHONE=real` to fail there instead, `=ask` to ask the user
/// first, or `=silent` for silence where it is granted.
///
/// A simulator records with the Mac's microphone, for which the Mac asks its
/// user on its own. Until they answered, a real one never opens there, and the
/// system ends the app after some seconds.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const microphone = String.fromEnvironment('MICROPHONE');
  final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
  final isMac = defaultTargetPlatform == TargetPlatform.macOS;

  late bool isReal, isDenied;
  late PlatformCaptureHand hand;
  late Directory directory;

  setUpAll(() async {
    const real = PlatformCaptureHand();
    final access = await (microphone == 'ask'
        ? real.requestAccess()
        : real.access());
    final isGranted = access == MicrophonePermission.granted;
    if (microphone == 'real' || microphone == 'ask')
      expect(isGranted, isTrue, reason: 'access');
    isDenied = !isGranted;
    isReal = isGranted && microphone != 'silent';
    debugPrint('VOICE over ${isReal ? 'the microphone' : 'silence'}');
    hand = PlatformCaptureHand(isSilent: !isReal);
    directory = Directory.systemTemp.createTempSync('mpx_voice_it_');
  });
  tearDownAll(() => directory.deleteSync(recursive: true));

  /// The app's sound as a recording has it: on iOS no microphone opens before
  /// the arbiter has set the session.
  Future<PolicySoundArbiter> holdSound() async {
    final arbiter = PolicySoundArbiter(
      policy: SoundPolicies.of(SoundPlatform.ios),
      hands: PlatformSoundHands.forPlatform() ?? FakeSoundHands(),
    );
    final starts = Completer<SoundVerdict>();
    final recording = arbiter.file(
      const SoundClaim(SoundKind.voiceRecording),
      onVerdict: (verdict) {
        if (!starts.isCompleted) starts.complete(verdict);
      },
    );
    final verdict = recording.verdict is SoundVerdict$Wait
        ? await starts.future.timeout(const Duration(seconds: 5))
        : recording.verdict;
    expect(verdict, isA<SoundVerdict$GoOn>());
    return arbiter;
  }

  /// What a test can make go away: on iOS the service behind the microphone,
  /// on a Mac without one a device that silence stands for.
  ({PcmCaptureHand hand, void Function()? lose, void Function() dispose})
  losable() {
    if (isIOS) {
      return (
        hand: hand,
        lose: () => AppleSystem.post(
          'AVAudioSessionMediaServicesWereResetNotification',
        ),
        dispose: () {},
      );
    }
    if (!isMac || isReal) return (hand: hand, lose: null, dispose: () {});
    final device = ExtraDevice.add();
    return (
      hand: _OnDevice(hand, ExtraDevice.id),
      lose: device.remove,
      dispose: device.remove,
    );
  }

  PcmCaptureHandContract.run(() async {
    final arbiter = await holdSound();
    final microphone = losable();
    return PcmCaptureHandHarness(
      hand: microphone.hand,
      elapse: () => Future.delayed(const Duration(milliseconds: 300)),
      denied: isDenied ? const PlatformCaptureHand() : null,
      loseDevice: microphone.lose,
      dispose: () async {
        microphone.dispose();
        await arbiter.dispose();
      },
    );
  });

  VoiceRecorderContract.run(() async {
    final sound = await holdSound();
    final microphone = losable();
    final arbiter = FakeSoundArbiter();
    return VoiceRecorderHarness(
      recorder: CodecVoiceRecorder(
        hand: microphone.hand,
        codec: LibopusCodec(),
        arbiter: arbiter,
        policy: VoiceRecordPolicy.ios,
      ),
      outputDirectory: directory.path,
      // A real device gives its sound in blocks, and takes a while to stop.
      tolerance: const Duration(milliseconds: 150),
      record: Future.delayed,
      exists: (path) => File(path).existsSync(),
      refuse: (reason) => arbiter.refuseNext = reason,
      loseSound: () => arbiter.last.give(const SoundVerdict.pause()),
      loseDevice: switch (microphone.lose) {
        null => null,
        final lose => () async {
          lose();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        },
      },
      dispose: () async {
        microphone.dispose();
        await sound.dispose();
      },
    );
  });

  test('a microphone lost as it records leaves a valid file', () async {
    final sound = await holdSound();
    addTearDown(sound.dispose);
    final microphone = losable();
    addTearDown(microphone.dispose);
    final lose = microphone.lose;
    if (lose == null) return markTestSkipped('No device can be lost here.');
    final codec = LibopusCodec();
    final recording = CodecVoiceRecorder(
      hand: microphone.hand,
      codec: codec,
      arbiter: FakeSoundArbiter(),
      policy: VoiceRecordPolicy.ios,
    ).start(outputPath: '${directory.path}/lost.ogg');
    await recording.started;
    await Future<void>.delayed(const Duration(seconds: 1));
    lose();
    final limit = Stopwatch()..start();
    while (recording.state.value.pause == null &&
        limit.elapsed < const Duration(seconds: 2)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    debugPrint('VOICE lost: told after ${limit.elapsedMilliseconds} ms');
    expect(recording.state.value.pause, VoicePause.deviceLost);
    final output = await recording.stop();
    final decoder = await codec.openDecoder(
      File(output.path).readAsBytesSync(),
    );
    final heard = decoder.length / OggOpusCodec.sampleRate;
    await decoder.close();
    expect(heard, inInclusiveRange(.85, 1.2));
    expect(
      output.duration.inMilliseconds,
      closeTo(heard * 1000, 1),
      reason: 'the length it says is the length it has',
    );
  });

  test('a voice under the app\'s own arbiter, paused and resumed', () async {
    final arbiter = PolicySoundArbiter(
      policy: SoundPolicies.of(SoundPlatform.ios),
      hands: PlatformSoundHands.forPlatform() ?? FakeSoundHands(),
    );
    addTearDown(arbiter.dispose);
    final recording = CodecVoiceRecorder(
      hand: hand,
      codec: LibopusCodec(),
      arbiter: arbiter,
      policy: VoiceRecordPolicy.ios,
    ).start(outputPath: '${directory.path}/arbiter.ogg');
    await recording.started;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await recording.pause();
    expect(arbiter.holders, isEmpty);
    await recording.resume();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final output = await recording.stop();
    expect(output.duration.inMilliseconds, inInclusiveRange(850, 1300));
  });

  test('how long a microphone takes', () async {
    final sound = await holdSound();
    addTearDown(sound.dispose);
    final opens = <int>[], closes = <int>[];
    for (var i = 0; i < 10; i++) {
      final watch = Stopwatch()..start();
      final feed = await hand.open();
      opens.add(watch.elapsedMilliseconds);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      watch.reset();
      await feed.close();
      closes.add(watch.elapsedMilliseconds);
    }
    for (final (name, times) in [('open', opens), ('close', closes)]) {
      times.sort();
      debugPrint('VOICE $name: ${times[5]} ms, at worst ${times.last} ms');
    }
    debugPrint('VOICE devices: ${await hand.devices()}');
  });
}

/// The same hand, whose default microphone is the device [_id].
final class _OnDevice implements PcmCaptureHand {
  const _OnDevice(this._hand, this._id);

  final PcmCaptureHand _hand;
  final String _id;

  @override
  Future<MicrophonePermission> access() => _hand.access();

  @override
  Future<MicrophonePermission> requestAccess() => _hand.requestAccess();

  @override
  Future<List<MicrophoneDevice>> devices() => _hand.devices();

  @override
  Future<PcmFeed> open({SoundInput input = const SoundInput.system()}) => _hand
      .open(input: input is SoundInput$System ? SoundInput.device(_id) : input);
}
