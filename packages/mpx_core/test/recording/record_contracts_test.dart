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
}
