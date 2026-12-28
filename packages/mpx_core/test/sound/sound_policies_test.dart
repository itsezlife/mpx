import 'package:mpx_core/src/playback/testing/manual_timers.dart';
import 'package:mpx_core/src/sound/policy_sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_arbiter.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_cell.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';
import 'package:mpx_core/src/sound/sound_policy.dart';
import 'package:mpx_core/src/sound/sound_route_policy.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';
import 'package:mpx_core/src/sound/testing/fake_sound_hands.dart';
import 'package:test/test.dart';

const _goOn = SoundVerdict.goOn();

final class _Rig {
  _Rig(this.policy) {
    arbiter = PolicySoundArbiter(
      policy: policy,
      hands: hands,
      startTimer: timers.start,
    );
    addTearDown(arbiter.dispose);
  }

  final SoundPolicy policy;
  final FakeSoundHands hands = FakeSoundHands();
  final ManualTimers timers = ManualTimers();
  late final PolicySoundArbiter arbiter;

  /// Files a claim whose participant does what it is told at once.
  Future<SoundHandle> file(
    SoundKind kind, {
    SoundOutput output = const SoundOutput.system(),
  }) async {
    late final SoundHandle handle;
    handle = arbiter.file(
      SoundClaim(kind, output: output),
      onVerdict: (verdict) {
        if (verdict is SoundVerdict$Pause || verdict is SoundVerdict$Stop) {
          handle.answer(SoundAnswer.done);
        }
      },
    );
    await pumpEventQueue();
    return handle;
  }

  Future<void> begin(SoundSystemEvent event) async {
    hands.begin(event);
    await pumpEventQueue();
  }

  Future<void> end(SoundSystemEvent event) async {
    hands.end(event);
    await pumpEventQueue();
  }

  Future<void> leave(SoundHandle handle) async {
    handle.dispose();
    await pumpEventQueue();
  }

  SoundDecision$Hold get held => hands.applied.last as SoundDecision$Hold;
}

SoundInputs _inputs(SoundPolicy policy, [Map<SoundSwitch, bool>? switches]) =>
    SoundInputs(switches: switches ?? const {}).over(policy.switches);

void main() {
  group('V-05 what the app does to other apps:', () {
    const mix = SoundStance.mix;
    const duck = SoundStance.duckOthers;
    const briefly = SoundStance.takeBriefly;
    const take = SoundStance.take;
    // Per kind: as the switches come, at the ear, and with both sound
    // switches turned the other way.
    const expected = {
      SoundPlatform.android: {
        SoundKind.videoSound: (mix, mix, mix),
        SoundKind.voiceMessage: (duck, take, take),
        SoundKind.roundMessage: (duck, take, take),
        SoundKind.music: (take, take, take),
        SoundKind.voiceRecording: (briefly, briefly, mix),
        SoundKind.roundRecording: (briefly, briefly, mix),
        SoundKind.recordedPreview: (mix, mix, mix),
        SoundKind.call: (briefly, briefly, briefly),
      },
      SoundPlatform.ios: {
        SoundKind.videoSound: (take, take, take),
        SoundKind.voiceMessage: (take, take, take),
        SoundKind.roundMessage: (take, take, take),
        SoundKind.music: (take, take, take),
        SoundKind.voiceRecording: (take, take, take),
        SoundKind.roundRecording: (take, take, mix),
        SoundKind.recordedPreview: (take, take, take),
        SoundKind.call: (mix, mix, mix),
      },
    };
    for (final platform in SoundPlatform.values) {
      for (final kind in SoundKind.holding) {
        test('${platform.name} ${kind.name} (A-20)', () {
          final policy = SoundPolicies.of(platform);
          final defaults = _inputs(policy);
          final turned = _inputs(policy, {
            SoundSwitch.pauseWhileRecording: false,
            SoundSwitch.pauseOthersForMessages: true,
          });
          final rule = policy.arbitration;
          expect((
            rule.stanceOf(kind, defaults),
            rule.stanceOf(kind, defaults, atEar: true),
            rule.stanceOf(kind, turned),
          ), expected[platform]?[kind] ?? (mix, mix, mix));
        });
      }
    }
  });

  group('V-06 holding and rest:', () {
    const s0 = Duration.zero;
    const half = Duration(milliseconds: 500);
    const s1 = Duration(seconds: 1);
    // Held while paused, after playback, after a recording, rest, after a
    // reset.
    const expected = {
      SoundPlatform.android: (true, s0, s0, SoundResting.unchanged, s0),
      SoundPlatform.ios: (true, s1, s0, SoundResting.ambient, s1),
      SoundPlatform.desktop: (false, half, half, SoundResting.unchanged, s0),
      SoundPlatform.web: (true, s0, s0, SoundResting.unchanged, s0),
    };
    for (final MapEntry(key: platform, :value) in expected.entries) {
      test('${platform.name} (A-21, A-25)', () {
        final holding = SoundPolicies.of(platform).holding;
        expect((
          holding.holdsWhilePaused,
          holding.releaseAfterPlayback,
          holding.releaseAfterCapture,
          holding.resting,
          holding.reapplyAfterReset,
        ), value);
      });
    }
  });

  group('V-19, V-20, V-32 routes and proximity:', () {
    const voice = SoundClaim(SoundKind.voiceMessage);
    const round = SoundClaim(SoundKind.roundMessage);
    const music = SoundClaim(SoundKind.music);
    const raised = SoundClaim(
      SoundKind.voiceRecording,
      output: SoundOutput.earpiece(),
    );
    const heldByHand = SoundClaim(SoundKind.voiceRecording);

    test('V-32 output', () {
      const chosen = SoundInputs(outputDevice: 'desk');
      expect(
        {
          for (final platform in SoundPlatform.values)
            platform: SoundPolicies.of(platform).routes.outputOf(music, chosen),
        },
        {
          SoundPlatform.android: const SoundOutput.system(),
          SoundPlatform.ios: const SoundOutput.speakerUnlessHeadset(),
          SoundPlatform.desktop: const SoundOutput.device('desk'),
          SoundPlatform.web: const SoundOutput.system(),
        },
      );
    });

    test('P-41 how much louder at the ear', () {
      expect(
        {
          for (final platform in SoundPlatform.values)
            platform: (
              SoundPolicies.of(platform).routes.earGain,
              SoundPolicies.of(
                platform,
              ).routes.gainOf(const SoundOutput.system()),
            ),
        },
        {
          SoundPlatform.android: (0.0, 1.0),
          SoundPlatform.ios: (5.0, 1.0),
          SoundPlatform.desktop: (0.0, 1.0),
          SoundPlatform.web: (0.0, 1.0),
        },
      );
      const twice = SoundRoutePolicy(earGain: 6);
      expect(twice.gainOf(const SoundOutput.earpiece()), closeTo(2, .01));
      expect(const SoundRoutePolicy().gainOf(const SoundOutput.earpiece()), 1);
    });

    test('V-19 microphone', () {
      const chosen = SoundInputs(inputDevice: 'table');
      const byHeadset = SoundInputs(
        switches: {SoundSwitch.headsetMicrophone: true},
      );
      expect(
        {
          for (final platform in SoundPlatform.values)
            platform: (
              SoundPolicies.of(platform).routes.inputOf(chosen),
              SoundPolicies.of(platform).routes.inputOf(byHeadset),
            ),
        },
        {
          SoundPlatform.android: (
            const SoundInput.system(),
            const SoundInput.headset(),
          ),
          SoundPlatform.ios: (
            const SoundInput.headset(),
            const SoundInput.headset(),
          ),
          SoundPlatform.desktop: (
            const SoundInput.device('table'),
            const SoundInput.system(),
          ),
          SoundPlatform.web: (
            const SoundInput.device('table'),
            const SoundInput.system(),
          ),
        },
      );
    });

    // Voice, round, music, a raised recording, one held by hand.
    const near = {
      SoundPlatform.android: (true, true, false, false, false),
      SoundPlatform.ios: (true, true, false, true, false),
      SoundPlatform.desktop: (false, false, false, false, false),
      SoundPlatform.web: (false, false, false, false, false),
    };
    for (final MapEntry(key: platform, :value) in near.entries) {
      test('V-20 ${platform.name} at the ear', () {
        final policy = SoundPolicies.of(platform);
        bool follows(SoundClaim claim, {bool headset = false}) =>
            policy.routes.followsNear(claim, _inputs(policy), headset: headset);
        expect((
          follows(voice),
          follows(round),
          follows(music),
          follows(raised),
          follows(heldByHand),
        ), value);
        expect(follows(voice, headset: true), isFalse);
      });
    }

    test('V-20 starts over', () {
      expect(
        SoundPolicies.android.routes.restartsUnder,
        const Duration(seconds: 1),
      );
      expect(
        SoundPolicies.ios.routes.restartsUnder,
        const Duration(milliseconds: 1500),
      );
    });
  });

  test('A-27 only the browser pauses the other tabs', () async {
    for (final platform in SoundPlatform.values) {
      final rig = _Rig(SoundPolicies.of(platform));
      await rig.file(SoundKind.music);
      expect(rig.held.pausesOtherTabs, platform == SoundPlatform.web);
    }
  });

  test('A-29 what a dictation files, and a host may say otherwise', () {
    expect(
      {
        for (final platform in SoundPlatform.values)
          platform: SoundPolicies.of(platform).arbitration.dictation,
      },
      {
        SoundPlatform.android: null,
        SoundPlatform.ios: SoundKind.voiceRecording,
        SoundPlatform.desktop: SoundKind.voiceRecording,
        SoundPlatform.web: SoundKind.voiceRecording,
      },
    );
    expect(
      SoundPolicies.android.arbitration
          .copyWith(dictation: SoundKind.voiceRecording)
          .dictation,
      SoundKind.voiceRecording,
    );
    expect(
      SoundPolicies.ios.arbitration.copyWith(filesNoDictation: true).dictation,
      isNull,
    );
  });

  group('fixed:', () {
    test('B-15 music that a message set aside comes back only if it was '
        'there', () async {
      final rig = _Rig(SoundPolicies.android);
      await rig.leave(await rig.file(SoundKind.voiceMessage));
      expect(rig.arbiter.holders, isEmpty);

      final music = await rig.file(SoundKind.music);
      await rig.leave(await rig.file(SoundKind.voiceMessage));
      expect(music.verdict, const SoundVerdict.goOn(playing: false));
    });

    test('B-16 a sound the platform refused is asked for again', () async {
      final rig = _Rig(SoundPolicies.android);
      rig.hands.refusals = 1;
      final refused = await rig.file(SoundKind.music);
      expect(
        refused.verdict,
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
      final again = await rig.file(SoundKind.music);
      expect(rig.hands.applied, hasLength(2));
      expect(again.verdict, _goOn);
    });

    test('B-17 a pause by the user cancels the armed resume', () async {
      final rig = _Rig(SoundPolicies.android);
      final music = await rig.file(SoundKind.music);
      await rig.begin(SoundSystemEvent.lostBriefly);
      music.answer(SoundAnswer.silent);
      await rig.end(SoundSystemEvent.lostBriefly);
      expect(music.verdict, const SoundVerdict.goOn(playing: false));
    });

    // The focus goes with the call, before or after it is known for one, and
    // may be back before the call is over.
    const call = SoundSystemEvent.interruption;
    const focus = SoundSystemEvent.lostBriefly;
    for (final (order, begins, ends) in [
      ('the focus first', [focus, call], [focus, call]),
      ('the call first', [call, focus], [call, focus]),
      ('the call within', [focus, call], [call, focus]),
      ('no focus', [call], [call]),
    ]) {
      test('A-15, V-04 nobody resumes after a phone call, $order', () async {
        final rig = _Rig(SoundPolicies.android);
        final music = await rig.file(SoundKind.music);
        for (final event in begins) {
          await rig.begin(event);
        }
        expect(music.verdict, isA<SoundVerdict$Pause>());
        for (final event in ends) {
          await rig.end(event);
        }
        expect(
          music.verdict,
          const SoundVerdict.pause(after: SoundAfter.nothing),
        );
      });

      test('A-15 a phone call ends a recording, $order', () async {
        final rig = _Rig(SoundPolicies.android);
        final recording = await rig.file(SoundKind.voiceRecording);
        for (final event in begins) {
          await rig.begin(event);
        }
        expect(recording.verdict, isA<SoundVerdict$Stop>());
      });
    }

    test('B-18 the platform is told speech from music', () async {
      final rig = _Rig(SoundPolicies.android);
      await rig.leave(await rig.file(SoundKind.voiceMessage));
      await rig.file(SoundKind.music);
      expect(
        [
          for (final decision in rig.hands.applied)
            if (decision case SoundDecision$Hold(:final kinds)) kinds,
        ],
        [
          [SoundKind.voiceMessage],
          [SoundKind.music],
        ],
      );
    });

    test('B-52 the whole setup is applied again after a reset', () async {
      final rig = _Rig(SoundPolicies.ios);
      await rig.file(SoundKind.music);
      final before = rig.hands.applied.last;
      final count = rig.hands.applied.length;
      await rig.begin(SoundSystemEvent.servicesReset);
      rig.timers.elapse(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(rig.hands.applied.skip(count), [before]);
    });

    test('B-57 a short sound pauses nothing and asks for nothing', () async {
      final rig = _Rig(SoundPolicies.ios);
      final voice = await rig.file(SoundKind.voiceMessage);
      final count = rig.hands.applied.length;
      final tick = await rig.file(SoundKind.shortSound);
      expect(tick.verdict, _goOn);
      expect(voice.verdict, _goOn);
      expect(rig.hands.applied, hasLength(count));
    });

    test("B-92 the app's own playback is never recorded", () async {
      for (final platform in SoundPlatform.values) {
        for (final recording in [
          SoundKind.voiceRecording,
          SoundKind.roundRecording,
        ]) {
          final rig = _Rig(SoundPolicies.of(platform));
          final recorder = await rig.file(recording);
          final voice = await rig.file(SoundKind.voiceMessage);
          // Either the playback is refused or the recording has ended.
          expect(
            voice.verdict is SoundVerdict$Refused,
            !recorder.isOver,
            reason: '${platform.name} ${recording.name}',
          );
        }
      }
    });
  });

  group('the desktop and a recording (V-03):', () {
    test('the music pauses and comes back', () async {
      final rig = _Rig(SoundPolicies.desktop);
      final music = await rig.file(SoundKind.music);
      final recording = await rig.file(SoundKind.voiceRecording);
      expect(music.verdict, isA<SoundVerdict$Pause>());
      await rig.leave(recording);
      expect(music.verdict, _goOn);
    });

    test('one cell sets it back', () async {
      const preset = SoundPolicies.desktop;
      final rig = _Rig(
        preset.copyWith(
          arbitration: preset.arbitration.withCell(
            SoundKind.voiceRecording,
            SoundKind.music,
            const SoundCell.beside(),
          ),
        ),
      );
      final music = await rig.file(SoundKind.music);
      final recording = await rig.file(SoundKind.voiceRecording);
      expect(music.verdict, _goOn);
      expect(recording.verdict, _goOn);
    });
  });

  group('an app that plays only video (ADR 0004):', () {
    for (final platform in SoundPlatform.values) {
      test('${platform.name} pauses and comes back', () async {
        final rig = _Rig(SoundPolicies.videoOnly(platform));
        final video = await rig.file(SoundKind.videoSound);
        for (final event in [
          SoundSystemEvent.interruption,
          SoundSystemEvent.lostBriefly,
          SoundSystemEvent.duckRequest,
        ]) {
          await rig.begin(event);
          expect(video.verdict, isA<SoundVerdict$Pause>(), reason: event.name);
          await rig.end(event);
          expect(video.verdict, _goOn, reason: event.name);
        }
        await rig.begin(SoundSystemEvent.lostForGood);
        expect(video.verdict, const SoundVerdict.pause());
      });
    }
  });

  test("a host's own policy needs nothing of the presets", () async {
    final rig = _Rig(
      const SoundPolicy(
        arbitration: SoundArbitrationPolicy(
          table: {
            SoundKind.music: {SoundKind.music: SoundCell.duck(0.5)},
          },
          stances: {SoundKind.music: SoundStanceRule(SoundStance.duckOthers)},
        ),
        holding: SoundHoldingPolicy(resting: SoundResting.soloAmbient),
      ),
    );
    final first = await rig.file(SoundKind.music);
    final second = await rig.file(SoundKind.music);
    expect(first.verdict, const SoundVerdict.goOnAtLevel(0.5));
    expect(second.verdict, _goOn);
    expect(rig.held.stance, SoundStance.duckOthers);
  });
}
