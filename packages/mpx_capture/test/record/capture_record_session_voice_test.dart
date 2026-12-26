import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// The session over the recorder it is used with, down to the files: only the
/// microphone, the codec and the arbiter are fakes.
void main() {
  /// Files are written by the system, off the event queue.
  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
      await pumpEventQueue();
    }
  }

  for (final platform in [SoundPlatform.android, SoundPlatform.desktop]) {
    group('CaptureRecordSession over CodecVoiceRecorder, '
        '${platform.name}', () {
      late Directory directory;
      late FakePcmCaptureHand hand;
      late FakeSoundArbiter arbiter;

      CaptureRecordSession create(RecordSessionHost host) {
        directory = Directory.systemTemp.createTempSync('mpx_record_');
        addTearDown(() => directory.deleteSync(recursive: true));
        hand = FakePcmCaptureHand();
        arbiter = FakeSoundArbiter();
        var files = 0;
        return CaptureRecordSession(
          voice: CodecVoiceRecorder(
            hand: hand,
            codec: FakeOggOpusCodec(),
            arbiter: arbiter,
            policy: VoiceRecordPolicy.of(
              platform,
            ).copyWith(startDelay: Duration.zero),
          ),
          store: host.store,
          sender: host.sender,
          policy: RecordSessionPolicy.of(platform),
          rules: host.rules,
          createPath: (_) => '${directory.path}/${files++}.ogg',
        );
      }

      RecordSessionContract.run(
        (host) => RecordSessionHarness(
          session: create(host),
          record: (time) async {
            hand.speak(time);
            await settle();
          },
          refuseNext: () => arbiter.refuseNext = SoundRefusal.callInProgress,
          settle: settle,
          shortest: RecordSessionPolicy.of(platform).shortest,
        ),
      );

      test('what was sent is the only file left', () async {
        final host = RecordSessionHost();
        final session = create(host);
        addTearDown(session.dispose);
        session.start('owner');
        await settle();
        hand.speak(const Duration(seconds: 2));
        await settle();
        session.stopToPreview();
        await settle();
        session
          ..trim(const RecordTrim(Duration.zero, Duration(seconds: 1)))
          ..resume();
        await settle();
        hand.speak(const Duration(seconds: 1));
        await settle();
        // A call.
        arbiter.last.give(const SoundVerdict.stop());
        await settle();
        expect(session.phase.value, isA<RecordPhase$Preview>());
        session
          ..trim(const RecordTrim(Duration.zero, Duration(seconds: 1)))
          ..send();
        await settle();
        final (_, take) = host.sender.sent.single;
        expect(take.duration, const Duration(seconds: 1));
        expect(directory.listSync().map((file) => file.path), [take.path]);
        expect(arbiter.holding, isEmpty);
        expect(hand.isOpen, isFalse);
      });
    });
  }
}
