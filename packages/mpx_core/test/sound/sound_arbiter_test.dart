// The arbiter's core is pure Dart: this file runs under `dart test` alone, so
// it imports no library that reaches Flutter.
import 'dart:async';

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
import 'package:mpx_core/src/sound/sound_policy.dart';
import 'package:mpx_core/src/sound/sound_route_policy.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';
import 'package:mpx_core/src/sound/testing/fake_sound_hands.dart';
import 'package:test/test.dart';

const _goOn = SoundVerdict.goOn();
const _wait = SoundVerdict.wait();

/// One participant that keeps what it was told.
final class _Participant {
  _Participant(SoundArbiter arbiter, SoundClaim claim, {this.obeys = true}) {
    handle = arbiter.file(claim, onVerdict: _hear, onOutput: outputs.add);
  }

  final bool obeys;
  final List<SoundVerdict> told = [];
  final List<SoundOutput> outputs = [];
  late final SoundHandle handle;

  SoundVerdict get verdict => handle.verdict;

  void _hear(SoundVerdict verdict) {
    told.add(verdict);
    if (!obeys) return;
    if (verdict is SoundVerdict$Pause || verdict is SoundVerdict$Stop) {
      handle.answer(SoundAnswer.done);
    }
  }
}

final class _Rig {
  _Rig(
    SoundTable table, {
    SoundHoldingPolicy holding = const SoundHoldingPolicy(),
    SoundRoutePolicy routes = const SoundRoutePolicy(),
    Map<SoundKind, SoundStanceRule> stances = const {},
    Map<SoundSwitch, bool> switches = const {},
    SoundInputs Function() readInputs = _none,
  }) {
    arbiter = PolicySoundArbiter(
      policy: SoundPolicy(
        arbitration: SoundArbitrationPolicy(table: table, stances: stances),
        holding: holding,
        routes: routes,
        switches: switches,
      ),
      hands: hands,
      readInputs: readInputs,
      startTimer: timers.start,
    );
    addTearDown(arbiter.dispose);
  }

  static SoundInputs _none() => const SoundInputs();

  final FakeSoundHands hands = FakeSoundHands();
  final ManualTimers timers = ManualTimers();
  late final PolicySoundArbiter arbiter;

  Future<_Participant> file(
    SoundKind kind, {
    bool obeys = true,
    SoundOutput output = const SoundOutput.system(),
  }) async {
    final participant = _Participant(
      arbiter,
      SoundClaim(kind, output: output),
      obeys: obeys,
    );
    await pumpEventQueue();
    return participant;
  }

  Future<void> begin(SoundSystemEvent event) async {
    hands.begin(event);
    await pumpEventQueue();
  }

  Future<void> end(SoundSystemEvent event) async {
    hands.end(event);
    await pumpEventQueue();
  }

  List<SoundKind> get holders => [
    for (final claim in arbiter.holders) claim.kind,
  ];
}

Future<void> _leave(_Participant participant) async {
  participant.handle.dispose();
  await pumpEventQueue();
}

const _pause = SoundCell.pause();
const _pauseThenPlay = SoundCell.pause(SoundAfter.comesBackPlaying);
const _pauseThenBack = SoundCell.pause(SoundAfter.comesBackPaused);

void main() {
  group('a displaced holder', () {
    test('answers before the next one sounds, and before the platform is '
        'asked', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
      });
      final music = await rig.file(SoundKind.music, obeys: false);
      final voice = await rig.file(SoundKind.voiceMessage);

      expect(music.told, [
        _goOn,
        const SoundVerdict.pause(after: SoundAfter.comesBackPlaying),
      ]);
      expect(voice.verdict, _wait);
      expect(rig.hands.applied, hasLength(1));

      music.handle.answer(SoundAnswer.done);
      expect(voice.verdict, _wait, reason: 'the platform has yet to answer');
      await pumpEventQueue();
      expect(voice.told, [_goOn]);
      expect(rig.hands.applied, hasLength(2));
    });

    test('comes back playing', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
      });
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      await _leave(voice);

      expect(music.verdict, _goOn);
    });

    test('comes back paused, and may then sound by its own answer', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenBack},
      });
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      await _leave(voice);
      expect(music.verdict, const SoundVerdict.goOn(playing: false));

      music.handle.answer(SoundAnswer.done);
      await pumpEventQueue();
      expect(music.verdict, _goOn);
      expect(
        rig.hands.applied.last,
        const SoundDecision.hold(
          kinds: [SoundKind.music],
          stance: SoundStance.mix,
        ),
      );
    });

    test('stays paused when its cell says nothing follows', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pause},
      });
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      await _leave(voice);

      expect(music.verdict, const SoundVerdict.pause());
      expect(rig.holders, [SoundKind.music]);
    });

    test('does not come back once its user paused it', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
      });
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      music.handle.answer(SoundAnswer.silent);
      await _leave(voice);

      expect(music.verdict, const SoundVerdict.goOn(playing: false));
    });

    test('does not come back when it was silent before', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
      });
      final music = await rig.file(SoundKind.music);
      music.handle.answer(SoundAnswer.silent);
      final voice = await rig.file(SoundKind.voiceMessage);
      await _leave(voice);

      expect(music.verdict, const SoundVerdict.goOn(playing: false));
    });

    test('waits for the last of several interrupters, and one that gives '
        'nothing back wins', () async {
      const table = {
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
        SoundKind.voiceRecording: {
          SoundKind.music: _pauseThenPlay,
          SoundKind.voiceMessage: _pauseThenPlay,
        },
        SoundKind.videoSound: {SoundKind.music: _pause},
      };
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      final recording = await rig.file(SoundKind.voiceRecording);

      await _leave(voice);
      expect(music.verdict, isA<SoundVerdict$Pause>());
      final video = await rig.file(SoundKind.videoSound);
      expect(music.verdict, const SoundVerdict.pause());
      await _leave(recording);
      await _leave(video);
      expect(music.verdict, const SoundVerdict.pause());
    });

    test('that is stopped leaves with its answer', () async {
      const fade = Duration(milliseconds: 500);
      final rig = _Rig({
        SoundKind.voiceMessage: {
          SoundKind.voiceMessage: const SoundCell.stop(fade: fade),
        },
      });
      final first = await rig.file(SoundKind.voiceMessage, obeys: false);
      final second = await rig.file(SoundKind.voiceMessage);
      expect(first.verdict, const SoundVerdict.stop(fade: fade));
      expect(first.handle.isOver, isFalse);

      first.handle.answer(SoundAnswer.done);
      await pumpEventQueue();
      expect(first.handle.isOver, isTrue);
      expect(second.verdict, _goOn);
      expect(rig.holders, [SoundKind.voiceMessage]);
    });

    test('that never sounded is ended without an answer', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {
          SoundKind.voiceMessage: const SoundCell.stop(),
          SoundKind.music: _pause,
        },
      });
      final music = await rig.file(SoundKind.music, obeys: false);
      final first = await rig.file(SoundKind.voiceMessage, obeys: false);
      final second = await rig.file(SoundKind.voiceMessage);

      expect(first.told, [const SoundVerdict.stop()]);
      expect(first.handle.isOver, isTrue);
      music.handle.answer(SoundAnswer.done);
      await pumpEventQueue();
      expect(second.verdict, _goOn);
    });
  });

  group('a duck', () {
    const table = {
      SoundKind.voiceMessage: {
        SoundKind.music: SoundCell.duck(
          0.05,
          down: Duration(milliseconds: 500),
          up: Duration(milliseconds: 400),
        ),
      },
      SoundKind.music: {SoundKind.voiceMessage: SoundCell.enterDucked(0.05)},
      SoundKind.notificationSound: {
        SoundKind.music: SoundCell.duck(0.2),
        SoundKind.voiceMessage: SoundCell.duck(0.2),
      },
    };
    const low = SoundVerdict.goOnAtLevel(
      0.05,
      fade: Duration(milliseconds: 500),
    );
    const back = SoundVerdict.goOn(fade: Duration(milliseconds: 400));

    test('makes nobody wait and ends with its cause', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      expect(voice.verdict, _goOn);
      expect(music.verdict, low);

      await _leave(voice);
      expect(music.verdict, back);
    });

    test('is lifted while its cause is paused by its user', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      voice.handle.answer(SoundAnswer.silent);
      expect(music.verdict, back);
      voice.handle.answer(SoundAnswer.done);
      expect(music.verdict, low);
    });

    test('holds for a claim that arrives under it', () async {
      final rig = _Rig(table);
      final voice = await rig.file(SoundKind.voiceMessage);
      final music = await rig.file(SoundKind.music);
      expect(voice.verdict, _goOn);
      expect(music.told, [const SoundVerdict.goOnAtLevel(0.05)]);

      await _leave(voice);
      expect(music.verdict, _goOn);
    });

    test('is the lowest of several', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      final notice = await rig.file(SoundKind.notificationSound);
      expect(music.verdict, const SoundVerdict.goOnAtLevel(0.2));
      final voice = await rig.file(SoundKind.voiceMessage);
      expect(music.verdict, low);
      expect(voice.verdict, const SoundVerdict.goOnAtLevel(0.2));

      await _leave(voice);
      expect(
        music.verdict,
        const SoundVerdict.goOnAtLevel(0.2, fade: Duration(milliseconds: 400)),
      );
      await _leave(notice);
      expect(music.verdict, _goOn);
    });
  });

  group('a passing claim', () {
    test('sounds at once and asks nothing of the platform', () async {
      final rig = _Rig(const {});
      final tick = _Participant(
        rig.arbiter,
        const SoundClaim(SoundKind.shortSound),
      );
      expect(tick.verdict, _goOn);
      await pumpEventQueue();
      expect(rig.hands.applied, isEmpty);
      expect(rig.holders, isEmpty);
    });

    test('displaces no holder, whatever its cell says', () async {
      final rig = _Rig({
        SoundKind.shortSound: {
          SoundKind.music: _pause,
          SoundKind.voiceMessage: const SoundCell.stop(),
          SoundKind.videoSound: const SoundCell.wait(),
        },
      });
      final holders = [
        await rig.file(SoundKind.music),
        await rig.file(SoundKind.voiceMessage),
        await rig.file(SoundKind.videoSound),
      ];
      final before = [...rig.hands.applied];
      final tick = await rig.file(SoundKind.shortSound);

      expect(tick.verdict, _goOn);
      for (final holder in holders) {
        expect(holder.verdict, _goOn);
      }
      expect(rig.hands.applied, before);
    });

    test('is kept silent with a typed reason', () async {
      final rig = _Rig({
        SoundKind.shortSound: {
          SoundKind.voiceRecording: const SoundCell.refuse(
            SoundRefusal.microphoneTaken,
          ),
        },
      });
      await rig.file(SoundKind.voiceRecording);
      final tick = await rig.file(SoundKind.shortSound);
      expect(
        tick.verdict,
        const SoundVerdict.refused(SoundRefusal.microphoneTaken),
      );
      expect(tick.handle.isOver, isTrue);
    });
  });

  group('a claim', () {
    test('refused by the table changes nobody', () async {
      final rig = _Rig({
        SoundKind.voiceRecording: {
          SoundKind.music: _pause,
          SoundKind.call: const SoundCell.refuse(SoundRefusal.callInProgress),
        },
      });
      final music = await rig.file(SoundKind.music);
      await rig.file(SoundKind.call);
      final recording = await rig.file(SoundKind.voiceRecording);

      expect(
        recording.verdict,
        const SoundVerdict.refused(SoundRefusal.callInProgress),
      );
      expect(recording.told, isEmpty, reason: 'it is read from the handle');
      expect(music.verdict, _goOn);
    });

    test('whose player the platform refuses gives back what it took', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {
          SoundKind.music: const SoundCell.pause(SoundAfter.comesBackPlaying),
        },
      });
      final music = await rig.file(SoundKind.music);
      final voice = await rig.file(SoundKind.voiceMessage);
      expect(voice.verdict, _goOn);

      voice.handle.answer(SoundAnswer.refused);
      await pumpEventQueue();

      expect(
        voice.told.last,
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
      expect(music.told.last, _goOn);
    });

    test('refused by the platform gives back what it took', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
      });
      final music = await rig.file(SoundKind.music);
      rig.hands.refusals = 1;
      final voice = await rig.file(SoundKind.voiceMessage);

      expect(voice.told, [
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      ]);
      expect(rig.holders, [SoundKind.music]);
      expect(music.verdict, _goOn);
    });

    test(
      'that waits is no holder and is let in once the way is free',
      () async {
        final rig = _Rig({
          SoundKind.music: {SoundKind.call: const SoundCell.wait()},
        });
        final call = await rig.file(SoundKind.call);
        final music = await rig.file(SoundKind.music);
        expect(music.verdict, _wait);
        expect(rig.holders, [SoundKind.call]);

        await _leave(call);
        expect(music.told, [_goOn]);
        expect(rig.holders, [SoundKind.music]);
      },
    );

    test('reads the switch at the moment it arrives', () async {
      var inputs = const SoundInputs();
      final rig = _Rig(
        {
          SoundKind.voiceRecording: {
            SoundKind.music: const SoundCell.when(
              SoundSwitch.pauseWhileRecording,
              on: _pauseThenPlay,
              off: SoundCell.beside(),
            ),
          },
        },
        switches: {SoundSwitch.pauseWhileRecording: true},
        readInputs: () => inputs,
      );
      final music = await rig.file(SoundKind.music);
      await _leave(await rig.file(SoundKind.voiceRecording));
      expect(music.told, hasLength(3), reason: 'on by the policy');

      inputs = const SoundInputs(
        switches: {SoundSwitch.pauseWhileRecording: false},
      );
      await rig.file(SoundKind.voiceRecording);
      expect(music.told, hasLength(3));
      expect(music.verdict, _goOn);
    });

    test(
      'withdrawn while the platform is being asked is not admitted',
      () async {
        final rig = _Rig(const {});
        rig.hands.holdsAnswers = true;
        final music = await rig.file(SoundKind.music);
        music.handle.dispose();
        rig.hands.answerNext();
        await pumpEventQueue();

        expect(music.told, isEmpty);
        expect(rig.holders, isEmpty);
      },
    );

    test('stands, and the others hear, when one told throws', () async {
      final rig = _Rig({
        SoundKind.voiceMessage: {
          SoundKind.music: _pauseThenPlay,
          SoundKind.videoSound: _pauseThenPlay,
        },
      });
      final broken = rig.arbiter.file(
        const SoundClaim(SoundKind.music),
        onVerdict: (verdict) {
          if (verdict is SoundVerdict$Pause) throw StateError('broken');
        },
      );
      await pumpEventQueue();
      final video = await rig.file(SoundKind.videoSound);
      final told = <SoundVerdict>[];
      final errors = <Object>[];
      SoundHandle? voice;
      runZonedGuarded(
        () => voice = rig.arbiter.file(
          const SoundClaim(SoundKind.voiceMessage),
          onVerdict: told.add,
        ),
        (error, _) => errors.add(error),
      );
      expect(errors, [isA<StateError>()]);
      expect(video.verdict, isA<SoundVerdict$Pause>());
      expect(video.told.last, isA<SoundVerdict$Pause>());
      expect(voice, isNotNull, reason: 'whoever filed can give it up');
      broken.answer(SoundAnswer.done);
      await pumpEventQueue();
      expect(told, [_goOn]);
    });

    test('after the arbiter is disposed is refused', () async {
      final rig = _Rig(const {});
      await rig.arbiter.dispose();
      expect(
        rig.arbiter.file(const SoundClaim(SoundKind.music)).verdict,
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
      expect(rig.hands.isDisposed, isTrue);
    });
  });

  group('a system event', () {
    const table = {
      SoundSystemEvent.lostBriefly: {SoundKind.music: _pauseThenPlay},
      SoundSystemEvent.lostForGood: {SoundKind.music: _pause},
      SoundSystemEvent.duckRequest: {SoundKind.music: SoundCell.duck(0.2)},
    };

    test('that lasts gives the sound back when it ends', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      await rig.begin(SoundSystemEvent.lostBriefly);
      expect(music.verdict, isA<SoundVerdict$Pause>());
      expect(rig.hands.applied, hasLength(1), reason: 'not taken back');

      await rig.end(SoundSystemEvent.lostBriefly);
      expect(rig.hands.applied, hasLength(2));
      expect(music.verdict, _goOn);
    });

    test('that takes the sound for good is final', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      await rig.begin(SoundSystemEvent.lostBriefly);
      await rig.begin(SoundSystemEvent.lostForGood);
      await rig.end(SoundSystemEvent.lostBriefly);

      expect(music.verdict, const SoundVerdict.pause());
      rig.timers.elapse(Duration.zero);
      expect(
        rig.hands.applied.last,
        const SoundDecision.rest(SoundResting.unchanged),
      );
    });

    test('leaves a recording that goes on without the sound, and does not '
        'take it back for it', () async {
      final rig = _Rig(table);
      final recording = await rig.file(SoundKind.voiceRecording);
      await rig.begin(SoundSystemEvent.lostForGood);
      expect(recording.told, [_goOn]);
      expect(rig.hands.applied, hasLength(1));
    });

    test('is over once a new claim is given the sound', () async {
      final rig = _Rig({
        ...table,
        SoundKind.voiceMessage: {SoundKind.music: _pauseThenPlay},
      });
      final music = await rig.file(SoundKind.music);
      await rig.begin(SoundSystemEvent.lostBriefly);
      final voice = await rig.file(SoundKind.voiceMessage);
      expect(voice.verdict, _goOn);
      expect(music.verdict, isA<SoundVerdict$Pause>());

      await _leave(voice);
      expect(music.verdict, _goOn);
    });

    test('ducks for as long as it lasts', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      await rig.begin(SoundSystemEvent.duckRequest);
      expect(music.verdict, const SoundVerdict.goOnAtLevel(0.2));
      await rig.end(SoundSystemEvent.duckRequest);
      expect(music.verdict, _goOn);
    });

    test('that comes while the sound is being given makes the arbiter ask '
        'again', () async {
      final rig = _Rig(table);
      rig.hands.holdsAnswers = true;
      final recording = await rig.file(SoundKind.voiceRecording);
      await rig.begin(SoundSystemEvent.lostForGood);
      rig.hands.answerNext();
      await pumpEventQueue();
      expect(recording.verdict, _wait);
      rig.hands.answerNext();
      await pumpEventQueue();
      expect(recording.verdict, _goOn);
    });

    test('says whether another app plays', () async {
      final rig = _Rig(const {});
      await rig.begin(SoundSystemEvent.anotherApp);
      expect(rig.arbiter.otherAppPlays, isTrue);
      await rig.end(SoundSystemEvent.anotherApp);
      expect(rig.arbiter.otherAppPlays, isFalse);
    });
  });

  group('a lost sound service', () {
    test(
      'is set up whole again after its delay, and is told once it is',
      () async {
        final rig = _Rig(
          const {},
          holding: const SoundHoldingPolicy(
            reapplyAfterReset: Duration(seconds: 1),
          ),
        );
        await rig.file(SoundKind.music);
        var resets = 0;
        rig.arbiter.addResetListener(() => resets++);
        await rig.begin(SoundSystemEvent.servicesReset);
        expect(rig.hands.applied, hasLength(1));

        rig.hands.holdsAnswers = true;
        rig.timers.elapse(const Duration(seconds: 1));
        expect(rig.hands.applied, hasLength(2));
        expect(rig.hands.applied.last, rig.hands.applied.first);
        expect(resets, 0);
        rig.hands.answerNext();
        await pumpEventQueue();
        expect(resets, 1);
      },
    );

    test('is set to rest again while nothing holds', () async {
      final rig = _Rig(
        const {},
        holding: const SoundHoldingPolicy(resting: SoundResting.ambient),
      );
      rig.timers.elapse(Duration.zero);
      await pumpEventQueue();
      await rig.begin(SoundSystemEvent.servicesReset);
      rig.timers.elapse(Duration.zero);
      expect(rig.hands.applied, [
        const SoundDecision.rest(SoundResting.ambient),
        const SoundDecision.rest(SoundResting.ambient),
      ]);
    });
  });

  group('the platform', () {
    const resting = SoundDecision.rest(SoundResting.ambient);
    const holding = SoundHoldingPolicy(
      releaseAfterPlayback: Duration(seconds: 1),
      resting: SoundResting.ambient,
    );

    test('is at rest from the start, for the first short sound', () {
      final rig = _Rig(const {}, holding: holding);
      rig.timers.elapse(Duration.zero);
      expect(rig.hands.applied, [resting]);
    });

    test(
      'is released after its delay, unless something sounds by then',
      () async {
        final rig = _Rig(const {}, holding: holding);
        final first = await rig.file(SoundKind.music);
        await _leave(first);
        rig.timers.elapse(const Duration(milliseconds: 900));
        final second = await rig.file(SoundKind.music);
        rig.timers.elapse(const Duration(seconds: 2));
        expect(rig.hands.applied, isNot(contains(resting)));

        await _leave(second);
        rig.timers.elapse(const Duration(seconds: 1));
        expect(rig.hands.applied.last, resting);
      },
    );

    test('is released at once after a recording', () async {
      final rig = _Rig(const {}, holding: holding);
      await _leave(await rig.file(SoundKind.voiceRecording));
      rig.timers.elapse(Duration.zero);
      expect(rig.hands.applied.last, resting);
    });

    test('is kept by a paused holder, or not, by policy', () async {
      final keeps = _Rig(const {}, holding: holding);
      (await keeps.file(SoundKind.music)).handle.answer(SoundAnswer.silent);
      keeps.timers.elapse(const Duration(minutes: 1));
      expect(keeps.hands.applied, isNot(contains(resting)));

      final gives = _Rig(
        const {},
        holding: holding.copyWith(holdsWhilePaused: false),
      );
      final music = await gives.file(SoundKind.music);
      music.handle.answer(SoundAnswer.silent);
      gives.timers.elapse(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(gives.hands.applied.last, resting);
      music.handle.answer(SoundAnswer.done);
      expect(gives.hands.applied.last, isA<SoundDecision$Hold>());
    });

    test('is not asked again for the same thing', () async {
      final rig = _Rig({
        SoundKind.music: {SoundKind.music: const SoundCell.stop()},
      });
      await rig.file(SoundKind.music);
      final next = await rig.file(SoundKind.music);
      expect(next.verdict, _goOn);
      expect(rig.hands.applied, hasLength(1));
    });

    test(
      'hears the strongest stance of what sounds, and one microphone',
      () async {
        final rig = _Rig(
          const {},
          stances: {
            SoundKind.music: const SoundStanceRule(SoundStance.take),
            SoundKind.roundRecording: const SoundStanceRule(SoundStance.mix),
          },
        );
        await rig.file(SoundKind.music);
        await rig.file(SoundKind.roundRecording);
        expect(
          rig.hands.applied.last,
          const SoundDecision.hold(
            kinds: [SoundKind.music, SoundKind.roundRecording],
            stance: SoundStance.take,
            input: SoundInput.system(),
          ),
        );
      },
    );

    test('that gives no answer but an error is a refusal, and the error is '
        'not lost', () async {
      final errors = <Object>[];
      late SoundHandle handle;
      await runZonedGuarded(() async {
        final arbiter = PolicySoundArbiter(
          policy: const SoundPolicy(
            arbitration: SoundArbitrationPolicy(table: {}),
          ),
          hands: _BrokenHands(),
        );
        handle = arbiter.file(const SoundClaim(SoundKind.music));
        await pumpEventQueue();
      }, (error, _) => errors.add(error));
      expect(
        handle.verdict,
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      );
      expect(errors, isNotEmpty);
      expect(errors, everyElement(isA<StateError>()));
    });
  });

  group('the phone at the ear', () {
    const routes = SoundRoutePolicy(
      output: SoundOutput.speakerUnlessHeadset(),
      nearKinds: {
        SoundKind.voiceMessage: SoundSwitch.raiseToListen,
        SoundKind.voiceRecording: SoundSwitch.raiseToRecord,
      },
    );
    const switches = {
      SoundSwitch.raiseToListen: true,
      SoundSwitch.raiseToRecord: true,
    };

    test('moves a voice to the earpiece, and pauses it on leaving', () async {
      final rig = _Rig(const {}, routes: routes, switches: switches);
      final voice = await rig.file(SoundKind.voiceMessage);
      expect(voice.handle.output, const SoundOutput.speakerUnlessHeadset());
      expect((rig.hands.applied.last as SoundDecision$Hold).watchesNear, true);

      rig.hands.setNear(near: true);
      expect(voice.outputs, [const SoundOutput.earpiece()]);
      expect(
        (rig.hands.applied.last as SoundDecision$Hold).output,
        const SoundOutput.earpiece(),
      );
      await pumpEventQueue();
      rig.hands.setNear(near: false);
      expect(voice.verdict, const SoundVerdict.pause());
      expect(voice.handle.output, const SoundOutput.speakerUnlessHeadset());
    });

    test('leaves a kind without the sensor and a headset alone', () async {
      final rig = _Rig(const {}, routes: routes, switches: switches);
      final music = await rig.file(SoundKind.music);
      rig.hands
        ..setNear(near: true)
        ..setNear(near: false);
      expect(music.outputs, isEmpty);
      expect(music.verdict, _goOn);
      await _leave(music);

      final voice = await rig.file(SoundKind.voiceMessage);
      rig.hands
        ..setHeadset(connected: true)
        ..setNear(near: true);
      expect(voice.outputs, isEmpty);
      rig.hands.setNear(near: false);
      expect(voice.verdict, _goOn);
    });

    test('ends a recording started there, not one held by hand', () async {
      final rig = _Rig(const {}, routes: routes, switches: switches);
      final held = await rig.file(SoundKind.voiceRecording);
      rig.hands
        ..setNear(near: true)
        ..setNear(near: false);
      expect(held.verdict, _goOn);
      await _leave(held);

      rig.hands.setNear(near: true);
      final raised = await rig.file(
        SoundKind.voiceRecording,
        output: const SoundOutput.earpiece(),
      );
      rig.hands.setNear(near: false);
      await pumpEventQueue();
      expect(raised.told.last, const SoundVerdict.stop());
      expect(raised.handle.isOver, isTrue);
    });
  });

  test(
    'a chosen device moves what sounds as soon as the host says so',
    () async {
      var inputs = const SoundInputs();
      final rig = _Rig(
        const {},
        routes: const SoundRoutePolicy(followsChosenOutput: true),
        readInputs: () => inputs,
      );
      final music = await rig.file(SoundKind.music);
      inputs = const SoundInputs(outputDevice: 'desk');
      rig.arbiter.inputsChanged();
      expect(music.outputs, [const SoundOutput.device('desk')]);
      expect(
        (rig.hands.applied.last as SoundDecision$Hold).output,
        const SoundOutput.device('desk'),
      );
    },
  );

  group('armed ahead:', () {
    const gone = SoundSystemEvent.outputGone;
    const briefly = SoundSystemEvent.lostBriefly;
    const table = <SoundArrival, Map<SoundKind, SoundCell>>{
      gone: {
        SoundKind.music: _pause,
        SoundKind.voiceRecording: SoundCell.stop(),
      },
      briefly: {
        SoundKind.music: SoundCell.when(
          SoundSwitch.pauseWhileRecording,
          on: _pause,
          off: SoundCell.duck(0.2),
        ),
      },
      SoundKind.videoSound: {SoundKind.music: _pause},
    };

    test('what an event would pause, by the outputs that sound', () async {
      var inputs = const SoundInputs();
      final rig = _Rig(
        table,
        switches: const {SoundSwitch.pauseWhileRecording: true},
        readInputs: () => inputs,
      );
      final music = await rig.file(SoundKind.music);
      expect(rig.hands.armed, isEmpty);
      music.handle.outputId = 7;
      expect(rig.hands.armed, {
        gone: {7},
        briefly: {7},
      });

      // A cell that ducks pauses nothing.
      inputs = const SoundInputs(
        switches: {SoundSwitch.pauseWhileRecording: false},
      );
      rig.arbiter.inputsChanged();
      expect(rig.hands.armed, {
        gone: {7},
      });

      // Nor does one that is silent already.
      final video = await rig.file(SoundKind.videoSound);
      expect(rig.hands.armed, isEmpty);
      video.handle.outputId = 8;
      expect(rig.hands.armed, isEmpty);

      final recording = await rig.file(SoundKind.voiceRecording);
      recording.handle.outputId = 9;
      expect(rig.hands.armed, {
        gone: {9},
      });
      recording.handle.outputId = null;
      expect(rig.hands.armed, isEmpty);
    });

    test('is not told to the hands again while it stays', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      music.handle.outputId = 7;
      final armed = rig.hands.armings;
      rig.arbiter.inputsChanged();
      await rig.file(SoundKind.roundRecording);
      expect(rig.hands.armings, armed);
      await _leave(music);
      expect(rig.hands.armings, armed + 1);
    });

    test('one paused ahead hears its pause as ever', () async {
      final rig = _Rig(table);
      final music = await rig.file(SoundKind.music);
      music.handle.outputId = 7;
      music.told.clear();
      await rig.begin(gone);
      expect(rig.hands.pausedOutputs, {7});
      expect(music.told, [const SoundVerdict.pause()]);
    });

    test('one that may go on after all is told so once more', () async {
      var inputs = const SoundInputs();
      final rig = _Rig(
        table,
        switches: const {SoundSwitch.pauseWhileRecording: true},
        readInputs: () => inputs,
      );
      final music = await rig.file(SoundKind.music);
      music.handle.outputId = 7;
      music.told.clear();
      // The host's setting changed, and it has yet to say so.
      inputs = const SoundInputs(
        switches: {SoundSwitch.pauseWhileRecording: false},
      );
      await rig.begin(briefly);
      expect(rig.hands.pausedOutputs, {7});
      expect(music.told, [const SoundVerdict.goOnAtLevel(0.2)]);
      await rig.end(briefly);

      // Even when its verdict is the one it has.
      music.told.clear();
      rig.hands.report(const SoundSignal.began(gone, paused: {7}));
      expect(music.told, [const SoundVerdict.pause()]);
      final other = await rig.file(SoundKind.roundMessage);
      other.handle.outputId = 8;
      other.told.clear();
      rig.hands.report(const SoundSignal.began(gone, paused: {8}));
      expect(other.told, [_goOn]);
    });
  });
}

final class _BrokenHands implements SoundHands {
  @override
  Future<SoundApplied> apply(SoundDecision decision) async =>
      throw StateError('broken');

  @override
  Stream<SoundSignal> get signals => const Stream.empty();

  @override
  Future<void> dispose() async {}
}
