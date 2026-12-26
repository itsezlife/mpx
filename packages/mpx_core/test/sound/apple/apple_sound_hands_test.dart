import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The native side as the channel sees it.
final class _NativeHand {
  _NativeHand() {
    _messenger.setMockMethodCallHandler(channel, _answer);
  }

  final MethodChannel channel = const MethodChannel('test.mpx.sound');
  final List<MethodCall> calls = [];
  int refusals = 0;
  int? _open;
  Map<Object?, Object?> _armed = const {};
  final Set<int> paused = {};

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Iterable<Map<Object?, Object?>> of(String method) => [
    for (final call in calls)
      if (call.method == method) call.arguments as Map<Object?, Object?>,
  ];

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call);
    final arguments = call.arguments as Map<Object?, Object?>;
    final hand = arguments['hand'] as int?;
    switch (call.method) {
      case 'open':
        _open = hand;
      case 'close':
        if (_open == hand) _open = null;
      case 'arm':
        _armed = arguments['pauses']! as Map<Object?, Object?>;
      case 'apply':
        if (refusals > 0) {
          refusals--;
          return false;
        }
        return _open == hand;
    }
    return null;
  }

  Future<void> tell(String name, {bool began = true, int? hand}) async {
    if (hand == null && _open == null) return;
    final outputs = [
      if (began)
        for (final id in _armed[name] as List<Object?>? ?? const []) id! as int,
    ];
    paused.addAll(outputs);
    await _send('event', {
      'hand': hand ?? _open,
      'event': name,
      'began': began,
      'paused': outputs,
    });
  }

  Future<void> say(String method, {required bool on}) =>
      _send(method, {'hand': _open, 'on': on});

  Future<void> _send(String method, Map<String, Object?> arguments) =>
      _messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );

  void close() => _messenger.setMockMethodCallHandler(channel, null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const music = SoundDecision.hold(
    kinds: [SoundKind.music],
    stance: SoundStance.mix,
  );

  late _NativeHand native;
  setUp(() => native = _NativeHand());
  tearDown(() => native.close());

  SoundHandsContract.run(() {
    final native = _NativeHand();
    return SoundHandsHarness(
      hands: AppleSoundHands(channel: native.channel),
      events: const {
        SoundSystemEvent.interruption,
        SoundSystemEvent.outputGone,
        SoundSystemEvent.servicesReset,
        SoundSystemEvent.anotherApp,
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
    final hands = AppleSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    await hands.apply(
      const SoundDecision.hold(
        kinds: [SoundKind.voiceRecording],
        stance: SoundStance.mix,
        output: SoundOutput.speakerUnlessHeadset(),
        input: SoundInput.headset(),
        watchesNear: true,
      ),
    );
    await hands.apply(const SoundDecision.rest(SoundResting.ambient));
    await hands.apply(const SoundDecision.rest(SoundResting.unchanged));
    final [first, second, third] = native.of('apply').toList();
    expect(first..remove('hand'), {
      'active': true,
      'near': true,
      'category': 'playAndRecord',
      'mode': 'standard',
      'options': unorderedEquals(['allowBluetoothHandsFree', 'mixWithOthers']),
      'speaker': true,
      'headsetInput': true,
      'inputId': null,
    });
    expect(second['active'], isFalse);
    expect(second['near'], isFalse);
    expect(second['category'], 'ambient');
    expect(third['category'], isNull);
  });

  test('a host changes the setup of a decision', () async {
    final hands = AppleSoundHands(
      channel: native.channel,
      setupOf: (decision) => AppleSoundSetup.of(
        decision,
      )?.copyWith(mode: AppleSoundMode.moviePlayback),
    );
    addTearDown(hands.dispose);
    await hands.apply(music);
    expect(native.of('apply').single['mode'], 'moviePlayback');
  });

  test('hears the ear and the headset', () async {
    final hands = AppleSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    final heard = <SoundSignal>[];
    hands.signals.listen(heard.add);
    await hands.apply(music);
    await native.say('near', on: true);
    await native.say('headset', on: true);
    await native.say('headset', on: false);
    await pumpEventQueue();
    expect(heard, const [
      SoundSignal.near(near: true),
      SoundSignal.headset(connected: true),
      SoundSignal.headset(connected: false),
    ]);
  });

  test('what was told to hands before these is not heard', () async {
    final before = AppleSoundHands(channel: native.channel);
    await before.apply(music);
    final id = native.of('apply').single['hand']! as int;
    final hands = AppleSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    final heard = <SoundSignal>[];
    hands.signals.listen(heard.add);
    await hands.apply(music);
    await native.tell('interruption', hand: id);
    await pumpEventQueue();
    expect(heard, isEmpty);
    // Late, it takes nothing from the hands that work now.
    await before.dispose();
    await native.tell('interruption');
    await pumpEventQueue();
    expect(heard, const [SoundSignal.began(SoundSystemEvent.interruption)]);
  });

  test('nothing is armed until asked', () async {
    final hands = AppleSoundHands(channel: native.channel);
    addTearDown(hands.dispose);
    await hands.apply(music);
    expect(native.of('arm'), isEmpty);
  });

  test('without a native side it gives no sound', () async {
    final hands = AppleSoundHands(
      channel: const MethodChannel('test.mpx.sound.none'),
    );
    expect(await hands.apply(music), SoundApplied.failed);
    await hands.arm(const {
      SoundSystemEvent.outputGone: {1},
    });
    await hands.dispose();
  });

  group('open', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      final isApple = switch (platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => true,
        _ => false,
      };
      test('${platform.name}: ${isApple ? 'the hands' : 'none'}', () async {
        debugDefaultTargetPlatformOverride = platform;
        final hands = AppleSoundHands.open();
        debugDefaultTargetPlatformOverride = null;
        expect(hands, isApple ? isNotNull : isNull);
        await hands?.dispose();
      });
    }
  });
}
