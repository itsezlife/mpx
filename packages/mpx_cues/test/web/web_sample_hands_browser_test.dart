@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

import '../support/test_samples.dart';

const _tick = SampleSource.asset('tick.wav');
const _long = SampleSource.asset('long.wav');
const _none = SampleSource.asset('none.wav');

final AssetBundle _assets = TestAssets({
  'tick.wav': TestSamples.wav(),
  'long.wav': TestSamples.wav(frames: 48000 * 30),
  'text.wav': TestSamples.text,
});

/// The URL of a file as a page gets it from its user.
String _urlOf(Uint8List file) {
  final type = globalContext['Blob']! as JSFunction;
  final blob = type.callAsConstructor<JSObject>([file.toJS].toJS);
  final urls = globalContext['URL']! as JSObject;
  return urls.callMethod<JSString>('createObjectURL'.toJS, blob).toDart;
}

/// The page's `AudioContext`s, which the browser makes as ever.
final class _Contexts {
  factory _Contexts.watch() {
    final original = globalContext['AudioContext']! as JSFunction;
    final contexts = _Contexts._(original);
    globalContext['AudioContext'] = (() {
      final context = original.callAsConstructor<JSObject>();
      contexts.made.add(context);
      return context;
    }).toJS;
    return contexts;
  }

  _Contexts._(this._original);

  final JSFunction _original;
  final List<JSObject> made = [];

  String get state => (made.single['state']! as JSString).toDart;

  Future<void> call(String method) =>
      made.single.callMethod<JSPromise>(method.toJS).toDart;

  void restore() => globalContext['AudioContext'] = _original;
}

void _touch() {
  final type = globalContext['Event']! as JSFunction;
  globalContext.callMethod<JSAny?>(
    'dispatchEvent'.toJS,
    type.callAsConstructor<JSObject>('pointerup'.toJS),
  );
}

void main() {
  late _Contexts contexts;

  setUp(() => contexts = _Contexts.watch());
  tearDown(() => contexts.restore());

  SampleHands open({bool Function()? mayStart}) {
    final hands = DecodedSampleHands(
      SampleOutput.inBrowser(mayStart: mayStart ?? () => true)!,
      assets: _assets,
    );
    addTearDown(hands.dispose);
    return hands;
  }

  test('the browser lets a page sound untouched', () async {
    final hands = open();
    await hands.load(_tick);
    expect(
      await hands.play(_tick, volume: 0).ended,
      isTrue,
      reason: 'run it with CHROME_EXECUTABLE=tool/chrome.sh',
    );
  });

  SampleOutputContract.run(
    () => SampleOutputHarness(
      output: SampleOutput.inBrowser(mayStart: () => true)!,
      sound: TestSamples.wav(),
      broken: TestSamples.text,
    ),
  );

  SampleHandsContract.run(
    () => SampleHandsHarness(
      hands: open(),
      asset: _tick,
      file: SampleSource.file(_urlOf(TestSamples.wav())),
      broken: _none,
    ),
  );

  SamplePlayerContract.run(() {
    final player = PolicySamplePlayer(
      arbiter: FakeSoundArbiter(),
      hands: open(),
      policy: SamplePolicies.web,
    );
    return SamplePlayerHarness(
      player: player,
      asset: _tick,
      file: SampleSource.file(_urlOf(TestSamples.wav())),
      broken: _none,
      dispose: player.dispose,
    );
  });

  test('what the browser cannot read is not opened', () async {
    final hands = open();
    expect(await hands.load(const SampleSource.asset('text.wav')), isFalse);
    expect(await hands.load(const SampleSource.file('blob:nothing')), isFalse);
    expect(await hands.load(_tick), isTrue);
  });

  test('an untouched page loads its samples, refuses to play them and makes '
      'no context', () async {
    final hands = DecodedSampleHands(
      SampleOutput.inBrowser()!,
      assets: _assets,
    );
    addTearDown(hands.dispose);
    expect(await hands.load(_tick), isTrue);
    expect(await hands.play(_tick, volume: 0).ended, isFalse);
    // An event a script made is no touch.
    _touch();
    expect(await hands.play(_tick, volume: 0).ended, isFalse);
    expect(contexts.made, isEmpty);
  });

  test('the first touch wakes the one context, before any play', () async {
    var isTouched = false;
    final hands = open(mayStart: () => isTouched);
    await hands.load(_tick);
    expect(await hands.play(_tick, volume: 0).ended, isFalse);
    isTouched = true;
    _touch();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(contexts.state, 'running');
    final first = hands.play(_tick, volume: 0);
    final second = hands.play(_tick, volume: 0);
    expect(await first.ended, isTrue);
    expect(await second.ended, isTrue);
    expect(contexts.made, hasLength(1));
  });

  test('a context the browser stops ends what sounds, and the next touch '
      'wakes it', () async {
    final hands = open();
    await hands.load(_tick);
    await hands.load(_long);
    await hands.play(_tick, volume: 0).ended;
    final voice = hands.play(_long, volume: 0);
    await contexts('suspend');
    expect(await voice.ended, isTrue);
    _touch();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(contexts.state, 'running');
    expect(await hands.play(_tick, volume: 0).ended, isTrue);
    expect(contexts.made, hasLength(1));
  });

  test('a stop before the context runs plays nothing', () async {
    final hands = open();
    await hands.load(_long);
    final voice = hands.play(_long, volume: 0)..stop();
    expect(await voice.ended, isFalse);
  });

  test('disposed hands close the context', () async {
    final hands = open();
    await hands.load(_long);
    await hands.load(_tick);
    await hands.play(_tick, volume: 0).ended;
    final voice = hands.play(_long, volume: 0);
    await hands.dispose();
    expect(await voice.ended, isTrue);
    expect(contexts.state, 'closed');
  });

  test('the platform answers with hands', () async {
    final hands = PlatformSampleHands.forPlatform();
    expect(hands, isA<DecodedSampleHands<Object>>());
    await hands!.dispose();
  });
}
