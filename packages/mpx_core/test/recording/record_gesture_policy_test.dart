import 'package:mpx_core/src/recording/record_gesture_event.dart';
import 'package:mpx_core/src/recording/record_gesture_policies.dart';
import 'package:mpx_core/src/recording/record_gesture_policy.dart';
import 'package:mpx_core/src/recording/record_gesture_rules.dart';
import 'package:mpx_core/src/recording/record_intent.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/record_skin_policy.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/testing.dart';
import 'package:test/test.dart';

import 'record_gesture_rig.dart';

void main() {
  RecordGestureRig held(RecordGesturePolicy policy) =>
      RecordGestureRig(policy)..hold();

  group('V-09 the hold', () {
    for (final (policy, hold) in [
      (RecordGesturePolicies.android, 150),
      (RecordGesturePolicies.ios, 190),
      (RecordGesturePolicies.desktop, 120),
    ]) {
      test('R-17 records after $hold ms, not before', () {
        final rig = RecordGestureRig(policy)..down();
        expect(rig.state.wakesAt, Duration(milliseconds: 1000 + hold));
        rig.pass(hold - 1);
        expect(rig.said, '-');
        rig.pass(1);
        expect(rig.said, 'start');
        expect(rig.state.wakesAt, isNull);
      });
    }

    test('R-17 a late timer changes nothing: the release comes after the '
        'start', () {
      final rig = RecordGestureRig(RecordGesturePolicies.ios)
        ..down()
        ..now += 191
        ..release();
      expect(rig.said, 'start send');
    });

    test('R-18 the web offers the kinds after 400 ms', () {
      final rig = RecordGestureRig(RecordGesturePolicies.web)
        ..down()
        ..pass(399);
      expect(rig.said, '-');
      rig.pass(1);
      expect(rig.said, 'menu?');
      rig.release();
      expect(rig.said, '-', reason: 'the click that ends it is swallowed');
    });

    test('R-18 the desktop hears a tap for 320 ms', () {
      for (final (after, said) in [(319, 'send other kind!'), (320, 'send')]) {
        final rig = RecordGestureRig(RecordGesturePolicies.desktop)
          ..down()
          ..pass(after)
          ..phase = RecordGestureRig.held
          ..intents.clear()
          ..release();
        expect(rig.said, said);
      }
    });
  });

  group('V-09 the second press guard', () {
    test('R-21 a press inside it gives no intent, whatever follows', () {
      final rig = RecordGestureRig(RecordGesturePolicies.ios)
        ..click()
        ..intents.clear()
        ..pass(349)
        ..down()
        ..pass(500)
        ..move(left: 200)
        ..release();
      expect(rig.said, '-');
    });

    test('R-21 it counts from the last press that was heard', () {
      final rig = RecordGestureRig(RecordGesturePolicies.ios)..click();
      for (var i = 0; i < 6; i++) {
        rig
          ..pass(50)
          ..click();
      }
      // At 0, 400: every 100 ms a tap, one in four is heard.
      expect(rig.said, 'other hold! other hold!');
    });

    test('R-21 a burst while a recording starts records once', () {
      for (final policy in [
        RecordGesturePolicies.desktop,
        RecordGesturePolicies.web,
      ]) {
        final rig = RecordGestureRig(policy)
          ..key(RecordKey.recordVoice)
          ..click()
          ..intents.clear()
          ..phase = RecordGestureRig.starting;
        for (var i = 0; i < 5; i++) {
          rig
            ..click()
            ..pass(20);
        }
        expect(rig.said, '-');
      }
    });
  });

  group('V-09 progress is a function of the events so far', () {
    test('R-30 R-32 Android: from the first move, to min(35 %, 140) and '
        '57', () {
      final rig = RecordGestureRig(RecordGesturePolicies.android)
        ..down()
        ..move(left: 20)
        ..pass(150)
        ..phase = RecordGestureRig.held
        ..move(left: 20);
      expect(rig.progress, const RecordGestureProgress());
      rig.move(left: 90, up: 28.5);
      expect(rig.progress, const RecordGestureProgress(cancel: 0.5, lock: 0.5));
    });

    test('R-30 Android: 35 % of a narrow row', () {
      const policy = RecordGesturePolicies.android;
      RecordGestureState after(double rowWidth) {
        final context = RecordGestureContext(
          phase: RecordGestureRig.held,
          rowWidth: rowWidth,
        );
        final rig = RecordGestureRig(policy)..hold();
        return policy
            .step(
              rig.state,
              const RecordGestureEvent.moved(
                at: Duration(seconds: 9),
                dx: -35,
                dy: 0,
              ),
              context,
            )
            .state;
      }

      expect(after(200).progress.cancel, 0.5);
      expect(after(1000).progress.cancel, 0.25);
    });

    test('R-30 R-32 iOS: from the press, to 150 and 105', () {
      final rig = held(RecordGesturePolicies.ios)..move(left: 75, up: 21);
      expect(rig.progress, const RecordGestureProgress(cancel: 0.5, lock: 0.2));
      rig.move(up: 107);
      expect(rig.progress.lock, 1);
      expect(rig.said, '-', reason: 'drawn full before it locks');
    });

    test('R-30 R-32 the desktop: out of the control, and the height of the '
        'lock', () {
      final rig = held(RecordGesturePolicies.desktop)
        ..move(up: 20, isInside: false);
      expect(rig.progress, const RecordGestureProgress(cancel: 1, lock: 0.25));
      rig.move(up: 20);
      expect(rig.progress.cancel, 0);
    });

    test('to the right and down is no progress', () {
      final rig = held(RecordGesturePolicies.ios)..move(left: -40, up: -40);
      expect(rig.progress, const RecordGestureProgress());
    });

    test('it stands where the press ended, until the next one', () {
      final rig = held(RecordGesturePolicies.android)
        ..move(left: 140)
        ..move(left: 10)
        ..release();
      expect(rig.progress.cancel, 1);
      rig
        ..phase = RecordGestureRig.idle
        ..down();
      expect(rig.progress, const RecordGestureProgress());
    });

    test('the same events give the same state', () {
      final [a, b] = [
        for (var i = 0; i < 2; i++)
          held(RecordGesturePolicies.ios)..move(left: 12, up: 34),
      ];
      expect(a.state, b.state);
      expect(a.state.hashCode, b.state.hashCode);
    });
  });

  group('a press whose recording ended by itself', () {
    for (final phase in [
      RecordGestureRig.preview,
      RecordGestureRig.idle,
      RecordGestureRig.finishing,
      RecordGestureRig.locked,
    ]) {
      test('has nothing more to say in ${phase.runtimeType}', () {
        final rig = held(RecordGesturePolicies.android)
          ..phase = phase
          ..release();
        expect(rig.said, '-');
      });
    }

    test('a click does not send what it was not pressed on', () {
      final rig = RecordGestureRig(RecordGesturePolicies.web)
        ..phase = RecordGestureRig.locked
        ..down()
        ..phase = RecordGestureRig.preview
        ..release();
      expect(rig.said, '-');
    });
  });

  test('V-08 the web is its own preset for every width and input', () {
    for (final input in RecordInputClass.values) {
      for (final width in RecordWidthClass.values) {
        final rules = RecordGesturePolicies.web.rulesFor(input, width);
        expect(rules, isA<RecordPressRules$Click>());
        expect(
          rules,
          isNot(RecordGesturePolicies.desktop.rulesFor(input, width)),
        );
      }
    }
    expect(RecordGesturePolicies.web.keys, isEmpty);
  });

  test('a host gives a narrow window a press of its own', () {
    final policy = RecordGesturePolicies.web.copyWith(
      narrowTouch: () => RecordGesturePolicies.ios.touch,
    );
    expect(policy.copyWith(narrowTouch: () => null), RecordGesturePolicies.web);
    RecordGestureRig pressed(RecordInputClass input, RecordWidthClass width) =>
        RecordGestureRig(policy, input: input, width: width)
          ..down()
          ..pass(1000);
    expect(
      pressed(RecordInputClass.touch, RecordWidthClass.narrow).said,
      'start',
    );
    expect(
      pressed(RecordInputClass.touch, RecordWidthClass.wide).said,
      'menu?',
    );
    expect(
      pressed(RecordInputClass.mouse, RecordWidthClass.narrow).said,
      'menu?',
    );
  });

  test('a host changes one number', () {
    final policy = RecordGesturePolicies.android.copyWith(
      touch: const RecordPressRules.hold(
        hold: Duration(milliseconds: 300),
        slide: RecordSlideRules.byDistance(cancelAt: 50, lockAt: 50),
      ),
    );
    final rig = RecordGestureRig(policy)..down();
    expect(rig.state.wakesAt, const Duration(milliseconds: 1300));
    rig
      ..pass(300)
      ..phase = RecordGestureRig.held
      ..move(left: 50);
    expect(rig.said, 'start cancel');
  });

  group('RecordIntent', () {
    test('does its part on a session', () async {
      final session = FakeRecordSession(recordsOn: {...RecordKind.values});
      addTearDown(session.dispose);
      bool apply(RecordIntent intent) =>
          intent.applyTo(session, ownerKey: 'owner');

      expect(apply(const RecordIntent.switchKind(RecordKind.round)), isTrue);
      expect(session.phase.value.kind, RecordKind.round);
      apply(const RecordIntent.start());
      apply(const RecordIntent.lock());
      await pumpEventQueue();
      expect(session.phase.value, isA<RecordPhase$RecordingLocked>());
      apply(const RecordIntent.stopToPreview());
      expect(session.phase.value, isA<RecordPhase$Preview>());
      apply(const RecordIntent.resume());
      expect(session.phase.value, isA<RecordPhase$RecordingLocked>());
      apply(const RecordIntent.cancel());
      expect(session.phase.value, isA<RecordPhase$Idle>());
      apply(const RecordIntent.start());
      await pumpEventQueue();
      apply(const RecordIntent.send());
      expect(session.phase.value, isA<RecordPhase$Finishing>());
    });

    test('leaves the control its own', () {
      final session = FakeRecordSession();
      addTearDown(session.dispose);
      const asks = [
        RecordIntent.showHint(RecordHint.hold),
        RecordIntent.offerKinds(),
        RecordIntent.askToDiscard(),
      ];
      for (final ask in asks) {
        expect(ask.isForControl, isTrue);
        expect(ask.applyTo(session, ownerKey: 'owner'), isFalse);
      }
      for (final intent in const [
        RecordIntent.pause(),
        RecordIntent.dictate(),
        RecordIntent.keepText(),
        RecordIntent.sendText(),
        RecordIntent.skipLastWords(),
        RecordIntent.togglePreview(),
      ]) {
        expect(intent.isForControl, isFalse);
        expect(intent.applyTo(session, ownerKey: 'owner'), isTrue);
      }
      expect(const RecordIntent.send().isForControl, isFalse);
    });
  });
}
