import 'dart:math' as math;

import 'package:mpx_core/src/recording/record_gesture_event.dart';
import 'package:mpx_core/src/recording/record_gesture_policies.dart';
import 'package:mpx_core/src/recording/record_gesture_policy.dart';
import 'package:mpx_core/src/recording/record_gesture_rules.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';
import 'package:mpx_core/src/speech/live_speech.dart';
import 'package:test/test.dart';

import 'record_gesture_rig.dart';

extension on RecordGestureRig {
  /// Slides from the press, [degrees] above the way to the left, until it is
  /// [along] the diagonal, with moves on the way there.
  void slide(double degrees, double along, {double from = 0}) {
    final angle = degrees * math.pi / 180;
    final whole = along / math.cos(angle - math.pi / 4);
    for (var at = from; at < whole; at += 4) {
      move(left: at * math.cos(angle), up: at * math.sin(angle));
    }
    // Past the rounding of the last bit.
    final end = whole + 1e-9;
    move(left: end * math.cos(angle), up: end * math.sin(angle));
  }
}

void main() {
  RecordGestureRig android(RecordDictationOffer offer) =>
      RecordGestureRig(RecordGesturePolicies.android)..offer = offer;

  RecordGestureRig held() => android(RecordDictationOffer.slide)..hold();

  RecordGestureRig dictating() => android(RecordDictationOffer.hold)
    ..down()
    ..pass(150)
    ..phase = RecordGestureRig.dictating
    ..move()
    ..intents.clear();

  group('V-56, the slide', () {
    test('G-90 (R-67) 63 along the diagonal gives nothing, and the other '
        'ways stand still', () {
      final rig = held()..slide(45, 12);
      final before = rig.progress;
      rig.slide(45, 63, from: 20);
      expect(rig.said, '-');
      expect(rig.progress.cancel, closeTo(before.cancel, 0.03));
      expect(rig.progress.lock, closeTo(before.lock, 0.06));
      expect(rig.progress.dictate, closeTo(63 / 64, 1e-6));
    });

    for (final degrees in [25.001, 45.0, 64.999]) {
      test('G-91 (R-67) 64 along it at ${degrees.round()} degrees dictates, '
          'G-97 and the rest of the press says nothing', () {
        final rig = held()..slide(degrees, 64);
        expect(rig.said, 'dictate');
        rig
          ..phase = RecordGestureRig.dictatingLocked
          ..move(left: 200, up: 10)
          ..release(left: 200, up: 10);
        expect(rig.said, '-');
      });
    }

    test('G-92 (R-67) at 24 and at 66 degrees it is another slide', () {
      final left = held()..slide(24, 50);
      expect(left.said, '-');
      expect(left.progress.dictate, 0);
      expect(left.progress.cancel, greaterThan(0.3));
      final up = held()..slide(66, 50);
      expect(up.progress.dictate, 0);
      expect(up.progress.lock, greaterThan(0.7));
    });

    test('G-93 (R-67) once aimed, 16 degrees still dictate', () {
      final rig = held()
        ..slide(45, 20)
        ..slide(16, 64, from: 24);
      expect(rig.said, 'dictate');
    });

    test('G-94 (R-67) off by more, or back at the press, it aims no more', () {
      final rig = held()
        ..slide(45, 30)
        ..slide(14, 40, from: 40);
      expect(rig.said, '-');
      expect(rig.progress.dictate, 0);
      expect(rig.progress.cancel, greaterThan(0.2));
      rig
        ..slide(45, 30)
        ..move(left: 6, up: 6);
      expect(rig.progress.dictate, 0);
    });

    test('G-95 (R-67) a release while aiming sends', () {
      final rig = held()
        ..slide(25.001, 63)
        ..release(left: 63, up: 29);
      expect(rig.said, 'send');
    });

    test('G-96 (R-67, R-33) a touch taken while aiming locks', () {
      final rig = held()
        ..slide(45, 60)
        ..steal();
      expect(rig.said, 'lock');
    });

    test('G-98 (R-67) without the offer it does not dictate', () {
      for (final platform in SoundPlatform.values) {
        final rig = RecordGestureRig(RecordGesturePolicies.of(platform))
          ..hold()
          ..slide(45, 64);
        expect(rig.said, isNot(contains('dictate')), reason: platform.name);
        expect(rig.progress.dictate, 0);
      }
    });

    test('only Android has the slide, whatever is offered', () {
      for (final platform in SoundPlatform.values) {
        final rig = RecordGestureRig(RecordGesturePolicies.of(platform))
          ..offer = RecordDictationOffer.slide
          ..hold()
          ..slide(45, 64);
        expect(
          rig.said.contains('dictate'),
          platform == SoundPlatform.android,
          reason: platform.name,
        );
      }
    });

    test('a round is not turned into one', () {
      const round = LiveRecording(ownerKey: 'owner', kind: RecordKind.round);
      final rig = android(RecordDictationOffer.slide)
        ..down()
        ..pass(150)
        ..phase = const RecordPhase.recordingHeld(round)
        ..move()
        ..intents.clear()
        ..slide(45, 64);
      expect(rig.said, isNot(contains('dictate')));
    });

    test('a host sets another way', () {
      const rules = RecordPressRules.hold(
        hold: Duration(milliseconds: 100),
        slide: RecordSlideRules.byDistance(
          cancelAt: 300,
          lockAt: 300,
          dictates: RecordDictationAim(commitsAt: 30, within: 40, from: 5),
        ),
      );
      final rig =
          RecordGestureRig(
              const RecordGesturePolicy(touch: rules, mouse: rules),
            )
            ..offer = RecordDictationOffer.slide
            ..hold()
            ..slide(10, 30);
      expect(rig.said, 'dictate');
    });
  });

  group('V-56, holding instead of a forbidden voice', () {
    test('G-100 (R-68) with one kind a press dictates', () {
      final rig = android(RecordDictationOffer.hold)
        ..canSwitchKind = false
        ..down();
      expect(rig.said, 'dictate');
    });

    test('G-101 (R-68) with two it does once held', () {
      final rig = android(RecordDictationOffer.hold)
        ..down()
        ..pass(150);
      expect(rig.said, 'dictate');
    });

    test('G-102 (R-68) a round next is recorded', () {
      final rig = android(RecordDictationOffer.hold)
        ..phase = const RecordPhase.idle(kind: RecordKind.round)
        ..down()
        ..pass(150);
      expect(rig.said, 'start');
    });

    test('G-103 (R-68, R-21) a release while it starts drops it', () {
      final rig = android(RecordDictationOffer.hold)
        ..down()
        ..pass(150)
        ..phase = RecordGestureRig.starting
        ..intents.clear()
        ..release();
      expect(rig.said, 'send');
    });

    for (final (id, what, act, said)
        in <(String, String, void Function(RecordGestureRig rig), String)>[
          ('G-104 (R-68)', 'a release', (rig) => rig.release(), 'keep'),
          (
            'G-105 (R-68)',
            'the way to cancel',
            (rig) => rig.move(left: 140),
            'cancel',
          ),
          (
            'G-106 (R-68)',
            'the way to lock',
            (rig) => rig.move(up: 57),
            'lock',
          ),
          ('G-107 (R-68, R-33)', 'a taken touch', (rig) => rig.steal(), 'lock'),
          (
            'G-108 (R-68, R-35)',
            'a tap on cancel',
            (rig) => rig.tap(RecordButton.cancel),
            'cancel',
          ),
          (
            'G-109 (R-68)',
            'locked, a press',
            (rig) => rig
              ..release()
              ..intents.clear()
              ..phase = RecordGestureRig.dictatingLocked
              ..down(),
            'text',
          ),
          (
            'G-110 (R-68)',
            'locked, a tap on pause',
            (rig) => rig
              ..phase = RecordGestureRig.dictatingLocked
              ..tap(RecordButton.pause),
            'pause',
          ),
          (
            'G-111 (R-68)',
            'locked, a tap on cancel',
            (rig) => rig
              ..phase = RecordGestureRig.dictatingLocked
              ..tap(RecordButton.cancel),
            'cancel',
          ),
          (
            'G-112 (R-68)',
            'paused, a tap on pause',
            (rig) => rig
              ..phase = RecordGestureRig.dictationPaused
              ..tap(RecordButton.pause),
            'resume',
          ),
          (
            'G-113 (R-68)',
            'paused, a click',
            (rig) => rig
              ..release()
              ..intents.clear()
              ..phase = RecordGestureRig.dictationPaused
              ..click(),
            'text',
          ),
          (
            'G-114 (R-68)',
            'paused, a tap on cancel',
            (rig) => rig
              ..phase = RecordGestureRig.dictationPaused
              ..tap(RecordButton.cancel),
            'cancel',
          ),
        ]) {
      test('$id $what gives $said', () {
        final rig = dictating();
        act(rig);
        expect(rig.said, said);
      });
    }

    test('waiting for the last words, only cancel is taken', () {
      final rig = dictating()
        ..release()
        ..intents.clear()
        ..phase = const RecordPhase.finishing(
          ownerKey: 'owner',
          kind: RecordKind.voice,
          speech: LiveSpeech(stage: LiveSpeechStage.loading()),
        )
        ..click()
        ..tap(RecordButton.pause);
      expect(rig.said, '-', reason: 'a second tap on send cuts no text short');
      rig.tap(RecordButton.cancel);
      expect(rig.said, 'cancel');
      rig
        ..phase = const RecordPhase.finishing(
          ownerKey: 'owner',
          kind: RecordKind.voice,
        )
        ..tap(RecordButton.cancel);
      expect(rig.said, '-');
    });

    test('one that is locked from its start goes on after the press', () {
      final rig = android(RecordDictationOffer.hold)
        ..down()
        ..pass(150)
        ..phase = const RecordPhase.starting(
          ownerKey: 'owner',
          kind: RecordKind.voice,
          isLocked: true,
        )
        ..intents.clear()
        ..move(left: 200)
        ..release(left: 200);
      expect(rig.said, '-');
    });

    test('a host that offers it elsewhere keeps the gestures there', () {
      final web = RecordGestureRig(RecordGesturePolicies.web)
        ..offer = RecordDictationOffer.hold
        ..click();
      expect(web.said, 'dictate lock');
      final desktop = RecordGestureRig(RecordGesturePolicies.desktop)
        ..offer = RecordDictationOffer.hold
        ..key(RecordKey.recordVoice);
      expect(desktop.said, 'dictate lock');
      desktop
        ..phase = RecordGestureRig.dictatingLocked
        ..key(RecordKey.dismiss)
        ..key(RecordKey.submit);
      expect(desktop.said, 'discard? text');
    });
  });
}
