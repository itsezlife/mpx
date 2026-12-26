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

  for (final asksOnLeave in [false, true]) {
    group('FakeRecordSession, asks on leave: $asksOnLeave', () {
      RecordSessionContract.run((host) {
        final session = FakeRecordSession(
          store: host.store,
          sender: host.sender,
          rules: host.rules,
          minimum: const Duration(milliseconds: 500),
          asksOnLeave: asksOnLeave,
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
