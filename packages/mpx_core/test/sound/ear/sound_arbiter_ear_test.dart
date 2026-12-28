// Pure Dart, as the arbiter's core is.
import 'package:mpx_core/src/playback/testing/manual_timers.dart';
import 'package:mpx_core/src/sound/ear/ear_sensors.dart';
import 'package:mpx_core/src/sound/ear/policy_raise_detector.dart';
import 'package:mpx_core/src/sound/ear/raise_detector.dart';
import 'package:mpx_core/src/sound/ear/raise_policy.dart';
import 'package:mpx_core/src/sound/policy_sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';
import 'package:mpx_core/src/sound/testing/fake_ear_sensors.dart';
import 'package:mpx_core/src/sound/testing/fake_sound_hands.dart';
import 'package:test/test.dart';

/// The arbiter of a platform with its ear, and a conversation in front whose
/// host starts [starts] when raised.
final class _Rig {
  _Rig(SoundPlatform platform, {this.starts}) {
    arbiter = PolicySoundArbiter(
      policy: SoundPolicies.of(platform),
      hands: hands,
      ear: ear = PolicyRaiseDetector(
        sensors: sensors,
        policy: RaisePolicy.of(platform),
        clock: () => clock,
      ),
      readInputs: () => inputs,
      startTimer: ManualTimers().start,
    );
    addTearDown(arbiter.dispose);
    ear.enter(
      RaiseSurface(
        mayStart: () => true,
        onRaised: (after) {
          raises.add(after);
          if (starts case final claim?) last = file(claim);
        },
      ),
    );
  }

  final SoundClaim? starts;
  final FakeEarSensors sensors = FakeEarSensors();
  final FakeSoundHands hands = FakeSoundHands();
  late final PolicySoundArbiter arbiter;
  late final PolicyRaiseDetector ear;
  Duration clock = Duration.zero;
  SoundInputs inputs = const SoundInputs(
    switches: {SoundSwitch.raiseToRecord: true},
  );
  final List<Duration> raises = [];
  final List<SoundVerdict> told = [];
  SoundHandle? last;

  SoundHandle file(SoundClaim claim) {
    late final SoundHandle handle;
    return handle = arbiter.file(
      claim,
      onVerdict: (verdict) {
        told.add(verdict);
        if (verdict is SoundVerdict$Pause || verdict is SoundVerdict$Stop) {
          handle.answer(SoundAnswer.done);
        }
      },
    );
  }

  Future<void> raise() async {
    await pumpEventQueue();
    sensors.holdUpright();
    await pumpEventQueue();
    sensors.setNear(near: true);
    await pumpEventQueue();
  }

  Future<void> lower() async {
    sensors.setNear(near: false);
    await pumpEventQueue();
  }
}

const _voice = SoundClaim(SoundKind.voiceMessage);
const _recording = SoundClaim(
  SoundKind.voiceRecording,
  output: SoundOutput.earpiece(),
);

void main() {
  for (final platform in [SoundPlatform.android, SoundPlatform.ios]) {
    group('${platform.name}:', () {
      test('P-37, P-38 a voice moves to the ear, and pauses away from '
          'it', () async {
        final rig = _Rig(platform);
        final voice = rig.file(_voice);
        await rig.raise();
        expect(voice.output, const SoundOutput.earpiece());
        final held = rig.hands.applied.last as SoundDecision$Hold;
        expect(held.output, const SoundOutput.earpiece());
        expect(held.watchesNear, isFalse, reason: 'one reads the sensor');
        await rig.lower();
        expect(rig.told.last, const SoundVerdict.pause());
        expect(voice.output, isNot(const SoundOutput.earpiece()));
      });

      test('raised again, a voice goes on where the policy says so', () async {
        final rig = _Rig(platform);
        rig.file(_voice);
        await rig.raise();
        await rig.lower();
        rig.told.clear();
        await rig.raise();
        expect(rig.told, [
          if (platform == SoundPlatform.ios)
            const SoundVerdict.goOn(playing: false),
        ]);
        expect(rig.raises, isEmpty, reason: 'it is no start of another');
      });

      test('P-37 one that is paused still follows the ear', () async {
        final rig = _Rig(platform);
        final voice = rig.file(_voice);
        await pumpEventQueue();
        voice.answer(SoundAnswer.silent);
        await rig.raise();
        expect(voice.output, const SoundOutput.earpiece());
      });

      test('R-63 a raise with nothing playing starts what the host '
          'plays, at the ear at once', () async {
        final rig = _Rig(platform, starts: _voice);
        await rig.raise();
        expect(rig.raises, [Duration.zero]);
        expect(rig.last!.verdict, const SoundVerdict.goOn());
        expect(rig.last!.output, const SoundOutput.earpiece());
      });

      test('R-63, R-65 or a recording, which ends once the phone is '
          'lowered', () async {
        final rig = _Rig(platform, starts: _recording);
        await rig.raise();
        expect(rig.last!.verdict, const SoundVerdict.goOn());
        await rig.lower();
        expect(rig.told.last, isA<SoundVerdict$Stop>());
        expect(rig.arbiter.holders, isEmpty);
      });

      test('R-66 a voice that ends at the ear lets the next thing '
          'start', () async {
        final rig = _Rig(platform);
        final voice = rig.file(_voice);
        await rig.raise();
        rig.clock += const Duration(seconds: 9);
        voice.dispose();
        await pumpEventQueue();
        expect(rig.raises, hasLength(1));
      });

      for (final (why, before) in <(String, void Function(_Rig))>[
        ('music', (rig) => rig.file(const SoundClaim(SoundKind.music))),
        ('a call', (rig) => rig.file(const SoundClaim(SoundKind.call))),
        (
          'a recording held by hand',
          (rig) => rig.file(const SoundClaim(SoundKind.voiceRecording)),
        ),
        ('a headset', (rig) => rig.hands.setHeadset(connected: true)),
        (
          'a phone call',
          (rig) => rig.hands.begin(SoundSystemEvent.interruption),
        ),
        (
          'the switch',
          (rig) => rig
            ..inputs = const SoundInputs(
              switches: {SoundSwitch.raiseToRecord: false},
            )
            ..arbiter.inputsChanged(),
        ),
      ]) {
        test('R-64, P-39 $why keeps a raise from starting anything, and the '
            'sensors off', () async {
          final rig = _Rig(platform, starts: _voice);
          await pumpEventQueue();
          before(rig);
          await rig.raise();
          expect(rig.raises, isEmpty);
          expect(rig.sensors.sensed, EarSense.nothing);
        });
      }

      test('P-39 a headset takes a voice from the ear and leaves it '
          'playing', () async {
        final rig = _Rig(platform);
        final voice = rig.file(_voice);
        await rig.raise();
        rig.hands.setHeadset(connected: true);
        await pumpEventQueue();
        expect(voice.output, isNot(const SoundOutput.earpiece()));
        expect(voice.verdict, const SoundVerdict.goOn());
        expect(rig.sensors.sensed, EarSense.nothing);
      });

      test('P-39 a sound of another app that passes leaves a voice at the '
          'ear', () async {
        final rig = _Rig(platform);
        final voice = rig.file(_voice);
        await rig.raise();
        rig.hands.begin(SoundSystemEvent.lostBriefly);
        await pumpEventQueue();
        expect(rig.told.last, isA<SoundVerdict$Pause>());
        rig.hands.end(SoundSystemEvent.lostBriefly);
        await pumpEventQueue();
        expect(voice.output, const SoundOutput.earpiece());
      });

      test('P-39 a phone call keeps a voice from moving to the ear', () async {
        final rig = _Rig(platform);
        final voice = rig.file(_voice);
        await pumpEventQueue();
        rig.hands.begin(SoundSystemEvent.interruption);
        await rig.raise();
        expect(voice.output, isNot(const SoundOutput.earpiece()));
      });

      test('P-40 the sensors go with the arbiter', () async {
        final rig = _Rig(platform);
        rig.file(_voice);
        await rig.raise();
        await rig.arbiter.dispose();
        expect(rig.sensors.isDisposed, isTrue);
      });
    });
  }

  test('R-62 what each preset starts by a raise', () {
    const on = SoundInputs(
      switches: {
        SoundSwitch.raiseToListen: true,
        SoundSwitch.raiseToRecord: true,
      },
    );
    expect(
      {
        for (final platform in SoundPlatform.values)
          platform: (
            SoundPolicies.of(platform).routes.startsByRaise(
              const SoundInputs().over(SoundPolicies.of(platform).switches),
            ),
            SoundPolicies.of(platform).routes.startsByRaise(on),
          ),
      },
      {
        SoundPlatform.android: (false, true),
        SoundPlatform.ios: (true, true),
        SoundPlatform.desktop: (false, false),
        SoundPlatform.web: (false, false),
      },
    );
  });
}
