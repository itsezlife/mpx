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
          shortest: session.minimum,
        );
      });
    });
  }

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
