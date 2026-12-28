import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  group('FakeRecordTakeStore', () {
    RecordTakeStoreContract.run(FakeRecordTakeStore.new);
  });

  group('FakeRecordSender', () {
    RecordSenderContract.run(() {
      final sender = FakeRecordSender();
      return RecordSenderHarness(
        sender: sender,
        sent: () => sender.sent,
        refuse: () => sender.takesEverything = false,
        readOf: sender.readOf,
      );
    });
  });

  for (final onLeave in RecordLeave.values) {
    group('FakeRecordSession, leaving: ${onLeave.name}', () {
      RecordSessionContract.run((host) {
        final session = FakeRecordSession(
          store: host.store,
          sender: host.sender,
          rules: host.rules,
          minimum: const Duration(milliseconds: 500),
          onLeave: onLeave,
        );
        return RecordSessionHarness(
          session: session,
          record: session.record,
          refuseNext: () => session.refuseNext = const RecordRefusal.failed(),
          listen: session.listen,
          refuseNextPlay: () => session.refuseNextPlay =
              const RecordRefusal.sound(SoundRefusal.callInProgress),
          askNext: () => session.asksNext = true,
          answer: session.answer,
          shortest: session.minimum,
        );
      });
    });
  }

  group('FakeRecordSession, neither played nor cut', () {
    RecordSessionContract.run((host) {
      final session = FakeRecordSession(
        store: host.store,
        sender: host.sender,
        rules: host.rules,
        plays: false,
        trimRules: null,
      );
      return RecordSessionHarness(
        session: session,
        record: session.record,
        refuseNext: () => session.refuseNext = const RecordRefusal.failed(),
      );
    });
  });

  group('FakeRecordSession, a round', () {
    RecordSessionContract.run((host) async {
      final session = FakeRecordSession(
        store: host.store,
        sender: host.sender,
        rules: host.rules,
        plays: false,
        knowsCamera: false,
      )..switchKind('somebody', RecordKind.round);
      await pumpEventQueue();
      return RecordSessionHarness(
        session: session,
        record: session.record,
        refuseNext: () => session.refuseNext = const RecordRefusal.failed(),
      );
    });

    test('a test holds the change of the camera and says what comes', () async {
      final session = FakeRecordSession(
        holdsSwitch: true,
        longest: const {RecordKind.round: Duration(minutes: 1)},
      )..switchKind('owner', RecordKind.round);
      addTearDown(session.dispose);
      RecordCamera camera() =>
          (session.phase.value as RecordPhase$RecordingHeld).recording.camera!;
      expect(session.longestOf(RecordKind.round), const Duration(minutes: 1));
      expect(session.longestOf(RecordKind.voice), isNull);
      session.start('owner');
      await pumpEventQueue();
      session.switchCamera();
      await pumpEventQueue();
      expect(camera().isSwitching, isTrue);
      const back = RecordCamera(canSwitch: true);
      session.endSwitch(back);
      expect(camera(), back);
    });
  });

  group('FakeRecordSession, dictation', () {
    RecordDictationContract.run((host) {
      final session = FakeRecordSession(
        store: host.store,
        sender: host.sender,
        rules: host.rules,
        speech: host.speech,
      );
      return RecordSessionHarness(
        session: session,
        record: session.record,
        refuseNext: () => session.refuseNext = const RecordRefusal.failed(),
      );
    }, hear: (session, text) => (session as FakeRecordSession).hear(text));
  });

  group('FakeRecordTextSink', () {
    RecordTextSinkContract.run(() {
      final sink = FakeRecordTextSink();
      return RecordTextSinkHarness(
        sink: sink,
        kept: () => sink.kept,
        sent: () => sink.sent,
        refuse: () => sink.takesEverything = false,
      );
    });
  });

  group('FakeRecordRecogniser', () {
    RecordRecogniserContract.run(() {
      final recogniser = FakeRecordRecogniser();
      return RecordRecogniserHarness(
        recogniser: recogniser,
        speech: [Float32List(4800)],
        afterSpeech: () =>
            recogniser.last.say(RecordDictationContract.wordsOf('one two')),
      );
    });

    test('says what became of a listening', () async {
      final recogniser = FakeRecordRecogniser(endsWithSound: false);
      final errors = <Object>[];
      recogniser
          .recognise('owner', Stream.value(Float32List(480)))
          .listen(null, onError: errors.add);
      await pumpEventQueue();
      expect(recogniser.last.samples, 480);
      expect(recogniser.last.isSoundDone, isTrue);
      expect(recogniser.last.isOver, isFalse);
      recogniser.last.fail();
      expect(errors, hasLength(1));
      expect(recogniser.last.isOver, isTrue);
    });
  });

  group('FakeRecordSession, a round', () {
    RecordSessionContract.run((host) async {
      final session = FakeRecordSession(
        store: host.store,
        sender: host.sender,
        rules: host.rules,
      )..switchKind('somebody', RecordKind.round);
      return RecordSessionHarness(
        session: session,
        record: session.record,
        refuseNext: () => session.refuseNext = const RecordRefusal.failed(),
        knowsCamera: true,
        listen: session.listen,
        refuseNextPlay: () =>
            session.refuseNextPlay = const RecordRefusal.failed(),
      );
    });

    test('has the picture of the camera, then of the take', () async {
      final session = FakeRecordSession()
        ..switchKind('owner', RecordKind.round)
        ..start('owner');
      addTearDown(session.dispose);
      await pumpEventQueue();
      const camera = RecordPicture(textureId: 1, size: MediaDimensions(3, 4));
      const recorded = RecordPicture(textureId: 2, size: MediaDimensions(4, 4));
      session.show(camera);
      final RecordPhase$RecordingHeld(:recording) =
          session.phase.value as RecordPhase$RecordingHeld;
      expect(recording.picture, camera);
      session.stopToPreview();
      RecordPicture? shown() =>
          (session.phase.value as RecordPhase$Preview).picture;
      expect(shown(), isNull);
      session.show(recorded);
      expect(shown(), recorded);
    });
  });
}
