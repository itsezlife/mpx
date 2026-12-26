import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

import '../fake_native_sound_hand.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const voice = SoundDecision.hold(
    kinds: [SoundKind.voiceMessage],
    stance: SoundStance.takeBriefly,
    output: SoundOutput.earpiece(),
    watchesNear: true,
  );

  late FakeNativeSoundHand native;
  setUp(() => native = FakeNativeSoundHand());
  tearDown(() => native.close());

  SoundHandsContract.run(() {
    final native = FakeNativeSoundHand();
    return SoundHandsHarness(
      hands: AndroidSoundHands(channel: native.channel),
      events: const {
        SoundSystemEvent.interruption,
        SoundSystemEvent.lostForGood,
        SoundSystemEvent.lostBriefly,
        SoundSystemEvent.duckRequest,
        SoundSystemEvent.outputGone,
      },
      begin: (event) => native.tell(event.name),
      end: (event) => native.tell(event.name, began: false),
      refuseNext: () => native.refusals = 1,
      output: () =>
          SoundTestOutput(id: 7, isPaused: () => native.paused.contains(7)),
      dispose: native.close,
    );
  });

  test('says the whole setup, and what the sensor is for', () async {
    final hands = AndroidSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    await hands.apply(voice);
    await hands.apply(const SoundDecision.rest(SoundResting.unchanged));
    final [hold, rest] = native.of('apply').toList();
    expect(hold..remove('hand'), {
      'active': true,
      'near': true,
      'focus': 'gainTransient',
      'usage': 'voiceCommunication',
      'content': 'speech',
      'devices': ['earpiece'],
      'deviceId': null,
    });
    expect(rest..remove('hand'), {'active': false, 'near': false});
  });

  test('a host changes the setup of a decision', () async {
    final hands = AndroidSoundHands(
      channel: native.channel,
      setupOf: (hold) => AndroidSoundSetup.of(
        hold,
      ).copyWith(focus: AndroidSoundFocus.gainTransientExclusive),
    );
    addTearDown(hands.dispose);
    await hands.apply(voice);
    expect(native.of('apply').single['focus'], 'gainTransientExclusive');
  });

  test('hears the ear and the headset', () async {
    final hands = AndroidSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    final heard = <SoundSignal>[];
    hands.signals.listen(heard.add);
    await native.say('near', on: true);
    await native.say('headset', on: true);
    await pumpEventQueue();
    expect(heard, const [
      SoundSignal.near(near: true),
      SoundSignal.headset(connected: true),
    ]);
  });

  test('what goes wrong on the native side is reported', () async {
    final events = RecordingDiagnostics.install();
    final hands = AndroidSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    await native.fail('near', 'IllegalStateException: no', 'at hand');
    expect(events.events, [
      isMpxEvent(
        level: MpxEventLevel.warning,
        op: SoundOp.handFailed,
        fields: {'step': 'near'},
        error: isA<PlatformException>().having(
          (error) => error.message,
          'message',
          'IllegalStateException: no',
        ),
      ),
    ]);

    events.clear();
    native.throws = PlatformException(code: 'gone');
    expect(await hands.apply(voice), SoundApplied.failed);
    expect(events.events, [
      isMpxEvent(
        level: MpxEventLevel.warning,
        op: SoundOp.handFailed,
        fields: {'step': 'apply'},
        error: isA<PlatformException>(),
      ),
    ]);
    expect(events.events.single.stackTrace, isNotNull);
  });

  testWidgets('a native side that never answers gives no sound, and the next '
      'one is asked for', (tester) async {
    final events = RecordingDiagnostics.install();
    final hands = AndroidSoundHands(channel: native.channel);
    native.hangs = true;
    SoundApplied? applied;
    unawaited(hands.apply(voice).then((result) => applied = result));
    await tester.pump(const Duration(seconds: 9));
    expect(applied, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(applied, SoundApplied.failed);
    expect(
      events.events.single,
      isMpxEvent(
        level: MpxEventLevel.warning,
        op: SoundOp.handSilent,
        fields: {'step': 'apply'},
      ),
    );
    native.hangs = false;
    expect(await hands.apply(voice), SoundApplied.done);
    await hands.dispose();
  });

  test('without a native side it gives no sound', () async {
    final hands = AndroidSoundHands(
      channel: const MethodChannel('test.mpx.sound.none'),
    );
    expect(await hands.apply(voice), SoundApplied.failed);
    await hands.dispose();
  });

  group('open', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      final isAndroid = platform == TargetPlatform.android;
      test('${platform.name}: ${isAndroid ? 'the hands' : 'none'}', () async {
        debugDefaultTargetPlatformOverride = platform;
        final hands = AndroidSoundHands.open();
        debugDefaultTargetPlatformOverride = null;
        expect(hands, isAndroid ? isNotNull : isNull);
        await hands?.dispose();
      });
    }
  });
}
