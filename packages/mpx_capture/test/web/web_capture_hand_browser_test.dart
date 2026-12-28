/// The microphone of a page, in a real browser with a made-up device.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/src/testing/page_microphone.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  late PageMicrophone page;
  late bool browserGives;
  setUpAll(() async => browserGives = await PageMicrophone.probe());
  setUp(() => page = PageMicrophone());
  tearDown(() => page.restore());

  PcmCaptureHandContract.run(
    () => PcmCaptureHandHarness(
      hand: PageMicrophone.hand(),
      elapse: () => Future.delayed(const Duration(milliseconds: 300)),
      loseDevice: () => page.unplug(),
    ),
  );

  VoiceRecorderContract.run(() {
    final arbiter = FakeSoundArbiter();
    return VoiceRecorderHarness(
      recorder: CodecVoiceRecorder(
        hand: PageMicrophone.hand(),
        codec: FakeOggOpusCodec(),
        arbiter: arbiter,
        policy: VoiceRecordPolicy.web.copyWith(startDelay: Duration.zero),
      ),
      outputDirectory: 'voices',
      tolerance: const Duration(milliseconds: 150),
      record: Future.delayed,
      exists: PageMicrophone.exists,
      refuse: (reason) => arbiter.refuseNext = reason,
      deny: () => page.access = 'denied',
      loseSound: () => arbiter.last.give(const SoundVerdict.pause()),
      loseDevice: () => page.unplug(),
    );
  });

  test('the browser gives its device', () {
    if (!browserGives) markTestSkipped('This machine has none.');
  });

  test('the sound of the device is heard', () async {
    final feed = await PageMicrophone.hand().open();
    // It beeps once a second.
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    await feed.close();
    final blocks = await feed.blocks.toList();
    double peakOf(Float32List block) =>
        block.fold(0, (peak, value) => value.abs() > peak ? value.abs() : peak);
    expect(blocks.map(peakOf), anyElement(greaterThan(.01)));
  });

  for (final (said, permission) in [
    ('prompt', MicrophonePermission.undecided),
    ('denied', MicrophonePermission.denied),
  ]) {
    test('without access ($said) nothing opens and nobody is asked', () async {
      page.access = said;
      final hand = PageMicrophone.hand();
      expect(await hand.access(), permission);
      await expectLater(hand.open(), throwsA(isA<CapturePermissionDenied>()));
      expect(page.asked, 0);
    });
  }

  test('asked and given, it may record though the browser still says it would '
      'ask; the device is let go', () async {
    page.access = 'prompt';
    final hand = PageMicrophone.hand();
    expect(await hand.requestAccess(), MicrophonePermission.granted);
    expect(page.tracks.single.readyState, 'ended');
    expect(await hand.access(), MicrophonePermission.granted);
    await (await hand.open()).close();
    page.access = 'denied';
    expect(await hand.access(), MicrophonePermission.denied);
  });

  test(
    'a browser that joins no two rates still gives 48000 a second',
    () async {
      page.refuseRates = true;
      final feed = await PageMicrophone.hand().open();
      final watch = Stopwatch()..start();
      await Future<void>.delayed(const Duration(seconds: 1));
      await feed.close();
      final seconds = watch.elapsedMilliseconds / 1000;
      final samples = (await feed.blocks.toList()).fold(
        0,
        (sum, block) => sum + block.length,
      );
      expect(page.refused, 1);
      expect(
        samples / seconds,
        closeTo(OggOpusCodec.sampleRate, OggOpusCodec.sampleRate * .08),
      );
    },
  );

  test('a closed microphone is off', () async {
    final feed = await PageMicrophone.hand().open();
    expect(page.tracks.single.readyState, 'live');
    await feed.close();
    expect(page.tracks.single.readyState, 'ended');
  });

  test('a browser that will not let its context go is reported, and stops '
      'nothing', () async {
    final events = RecordingDiagnostics.install();
    final prototype =
        (globalContext['AudioContext']! as JSObject)['prototype']! as JSObject;
    final close = prototype['close'];
    addTearDown(() => prototype['close'] = close);
    final feed = await PageMicrophone.hand().open();
    prototype['close'] = (() => Future<void>.error('stuck').toJS).toJS;
    final lost = expectLater(feed.blocks.drain<void>(), throwsA(anything));
    page.unplug();
    await lost;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await feed.close();
    expect(page.tracks.single.readyState, 'ended');
    expect(events.events, [
      isMpxEvent(
        level: MpxEventLevel.warning,
        op: RecordOp.microphoneNotFreed,
        error: isNotNull,
      ),
    ]);
  });

  test('a worklet that is not there is a failure, and lets the device '
      'go', () async {
    final hand = WebCaptureHand.create(worklet: Uri(path: '/nowhere.js'))!;
    await expectLater(hand.open(), throwsA(isA<CaptureFailed>()));
    expect(page.tracks.single.readyState, 'ended');
  });
}
