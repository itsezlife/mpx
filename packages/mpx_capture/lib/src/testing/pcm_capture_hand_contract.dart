import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/src/job/capture_job.dart';
import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a [PcmCaptureHand] contract run needs.
final class PcmCaptureHandHarness {
  /// Creates a harness. A device run leaves out what it cannot do by itself:
  /// a hand that is [denied], and losing the device.
  const PcmCaptureHandHarness({
    required this.hand,
    required this.elapse,
    this.denied,
    this.loseDevice,
    this.dispose,
  });

  /// The hand under test; access must already be granted.
  final PcmCaptureHand hand;

  /// Lets the open microphone hear about 300 ms.
  final Future<void> Function() elapse;

  /// The same hand where the user said no.
  final PcmCaptureHand? denied;

  /// Unplugs the open microphone.
  final FutureOr<void> Function()? loseDevice;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [PcmCaptureHand] meets; see its documentation. It opens
/// the microphone and plays nothing.
abstract final class PcmCaptureHandContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<PcmCaptureHandHarness> Function() create) {
    group('PcmCaptureHand contract', () {
      late PcmCaptureHandHarness harness;
      late PcmCaptureHand hand;
      final feeds = <PcmFeed>[];

      setUp(() async {
        harness = await create();
        hand = harness.hand;
      });
      tearDown(() async {
        for (final feed in feeds) {
          await feed.close();
        }
        feeds.clear();
        await harness.dispose?.call();
      });

      Future<PcmFeed> open([
        SoundInput input = const SoundInput.system(),
      ]) async {
        final feed = await hand.open(input: input);
        feeds.add(feed);
        return feed;
      }

      Future<List<Float32List>> hear(PcmFeed feed) async {
        final blocks = <Float32List>[];
        final done = Completer<void>();
        feed.blocks.listen(blocks.add, onDone: done.complete);
        await harness.elapse();
        await feed.close();
        await done.future;
        return blocks;
      }

      test('access is granted, and stays so when asked for', () async {
        expect(await hand.access(), MicrophonePermission.granted);
        expect(await hand.requestAccess(), MicrophonePermission.granted);
      });

      test('there is a microphone, each with an id of its own', () async {
        final devices = await hand.devices();
        expect(devices, isNotEmpty);
        expect({
          for (final device in devices) device.id,
        }, hasLength(devices.length));
        expect(
          devices.where((device) => device.isDefault).length,
          lessThanOrEqualTo(1),
        );
      });

      test('sound comes at 48000 samples a second, -1 to 1', () async {
        final blocks = await hear(await open());
        final samples = blocks.fold(0, (sum, block) => sum + block.length);
        // A device takes its time to start and to stop.
        expect(samples, inInclusiveRange(4800, OggOpusCodec.sampleRate));
        for (final block in blocks) {
          expect(block.every((sample) => sample.abs() <= 1), isTrue);
        }
      });

      test('what was heard before the first listener is kept', () async {
        final feed = await open();
        await harness.elapse();
        await feed.close();
        expect(await feed.blocks.toList(), isNotEmpty);
      });

      test('closing twice is harmless, and it opens again', () async {
        final feed = await open();
        await feed.close();
        await feed.close();
        expect(await hear(await open()), isNotEmpty);
      });

      test('a device that is gone is replaced by the default one', () async {
        final feed = await open(const SoundInput.device('no such device'));
        expect(await hear(feed), isNotEmpty);
      });

      test('every device in the list opens', () async {
        for (final device in await hand.devices()) {
          final feed = await open(SoundInput.device(device.id));
          await feed.close();
        }
      });

      test('without access nothing opens and nobody is asked', () async {
        final denied = harness.denied;
        if (denied == null) return markTestSkipped('Access is granted here.');
        expect(await denied.access(), isNot(MicrophonePermission.granted));
        await expectLater(
          denied.open(),
          throwsA(isA<CapturePermissionDenied>()),
        );
      });

      test('a lost device is told, once, and ends the sound', () async {
        final loseDevice = harness.loseDevice;
        if (loseDevice == null) {
          return markTestSkipped('No device can be unplugged here.');
        }
        final feed = await open();
        final heard = <Object>[];
        final done = Completer<void>();
        feed.blocks.listen(
          (block) => heard.add('sound'),
          onError: heard.add,
          onDone: done.complete,
        );
        await harness.elapse();
        await loseDevice();
        await done.future;
        expect(heard.first, 'sound');
        expect(
          heard.last,
          isA<CaptureFailed>().having(
            (error) => error.code,
            'code',
            CaptureFailed.deviceLost,
          ),
        );
        expect(heard.whereType<CaptureFailed>(), hasLength(1));
        await feed.close();
      });
    });
  }
}
