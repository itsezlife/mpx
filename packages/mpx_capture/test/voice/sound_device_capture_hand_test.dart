@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A silent device gives its sound in blocks, and a stop keeps the last one.
const Duration _slack = Duration(milliseconds: 150);

void main() {
  group('over the fake layer', () {
    PcmCaptureHandContract.run(() {
      final layer = FakeSoundDeviceLayer()
        ..inputs = const [
          SoundDevice(id: 'a', name: 'A', isDefault: true),
          SoundDevice(id: 'b', name: 'B'),
        ];
      return PcmCaptureHandHarness(
        hand: SoundDeviceCaptureHand(layer),
        elapse: () async {
          for (var i = 0; i < 15; i++) {
            layer.feed(Float32List(960));
          }
          await pumpEventQueue();
        },
        loseDevice: () => layer.lose(SoundDeviceKind.input),
        dispose: layer.dispose,
      );
    });
  });

  // The library is built on the hosts the tests run on, and its silent devices
  // take the time of real ones: Linux in CI, macOS here.
  group('over silent devices', () {
    PcmCaptureHandContract.run(() {
      final layer = SoundDeviceLayer.open(isSilent: true)!;
      return PcmCaptureHandHarness(
        hand: SoundDeviceCaptureHand(layer),
        elapse: () => Future.delayed(const Duration(milliseconds: 300)),
        dispose: layer.dispose,
      );
    });

    VoiceRecorderContract.run(() {
      final layer = SoundDeviceLayer.open(isSilent: true)!;
      final directory = Directory.systemTemp.createTempSync('mpx_device_');
      final arbiter = FakeSoundArbiter();
      return VoiceRecorderHarness(
        recorder: CodecVoiceRecorder(
          hand: SoundDeviceCaptureHand(layer),
          codec: FakeOggOpusCodec(),
          arbiter: arbiter,
          policy: VoiceRecordPolicy.desktop.copyWith(
            startDelay: Duration.zero,
            silentHead: Duration.zero,
          ),
        ),
        outputDirectory: directory.path,
        tolerance: _slack,
        record: Future.delayed,
        exists: (path) => File(path).existsSync(),
        refuse: (reason) => arbiter.refuseNext = reason,
        loseSound: () => arbiter.last.give(const SoundVerdict.pause()),
        dispose: () async {
          await layer.dispose();
          directory.deleteSync(recursive: true);
        },
      );
    });
  });

  test(
    'the devices are the inputs, and choosing one is the arbiter\'s',
    () async {
      final layer = FakeSoundDeviceLayer()
        ..inputs = const [
          SoundDevice(id: 'a', name: 'A', isDefault: true),
          SoundDevice(id: 'b', name: 'B'),
        ];
      addTearDown(layer.dispose);
      final hand = SoundDeviceCaptureHand(layer);
      expect(await hand.devices(), const [
        MicrophoneDevice(id: 'a', name: 'A', isDefault: true),
        MicrophoneDevice(id: 'b', name: 'B'),
      ]);
      layer.chooseInput('b');
      await (await hand.open(input: const SoundInput.device('a'))).close();
      expect(layer.openedInputs, ['b']);
    },
  );

  test('an input that does not open is a failure', () async {
    final layer = FakeSoundDeviceLayer()..inputs = [];
    addTearDown(layer.dispose);
    await expectLater(
      SoundDeviceCaptureHand(layer).open(),
      throwsA(isA<CaptureFailed>()),
    );
  });

  test('there is no web hand without a page', () {
    expect(WebCaptureHand.create(), isNull);
  });
}
