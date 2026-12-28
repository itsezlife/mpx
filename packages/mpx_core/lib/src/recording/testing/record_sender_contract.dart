import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/recording/testing/fake_record_sender.dart';

/// What a [RecordSender] contract run needs besides the sender.
final class RecordSenderHarness {
  /// Creates a harness around [sender].
  const RecordSenderHarness({
    required this.sender,
    required this.sent,
    this.refuse,
    this.readOf,
    this.dispose,
  });

  /// The sender under test.
  final RecordSender sender;

  /// The takes that reached the host, oldest first.
  final List<(Object, RecordedTake)> Function() sent;

  /// Makes the host take nothing from now on. Null when it always takes.
  final FutureOr<void> Function()? refuse;

  /// How many bytes of the output at a path the host holds. Null for a
  /// sender that does not read early.
  final FutureOr<int> Function(String path)? readOf;

  /// Releases what the harness made.
  final FutureOr<void> Function()? dispose;
}

/// The contract every [RecordSender] meets; see its documentation.
abstract final class RecordSenderContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RecordSenderHarness> Function() create) {
    group('RecordSender contract', () {
      late RecordSenderHarness harness;
      setUp(() async => harness = await create());
      tearDown(() async => harness.dispose?.call());

      const owner = 'owner';
      const voice = RecordedTake(
        path: '/recordings/1',
        kind: RecordKind.voice,
        duration: Duration(seconds: 3),
        waveform: [1, 2, 3],
        viewOnce: true,
      );
      RecordedTake round(String path) => RecordedTake(
        path: path,
        kind: RecordKind.round,
        duration: const Duration(seconds: 5),
      );

      test('a finished take reaches the host once, whole', () async {
        expect(await harness.sender.send(owner, voice), isTrue);
        expect(harness.sent(), [(owner, voice)]);
      });

      test('a take the host does not want is not sent', () async {
        final refuse = harness.refuse;
        if (refuse == null) return markTestSkipped('takes everything');
        await refuse();
        expect(await harness.sender.send(owner, voice), isFalse);
        expect(harness.sent(), isEmpty);
      });

      test('an output that grows is read as far as it stands, and sent once '
          'when it is whole', () async {
        final output = FakeGrowingOutput();
        harness.sender.begin(owner, output);
        output.write(1000);
        await pumpEventQueue();
        if (harness.readOf case final readOf?) {
          expect(await readOf(output.path), 1000);
        }
        expect(harness.sent(), isEmpty);

        output
          ..write(2500)
          ..finish(3000);
        await pumpEventQueue();
        if (harness.readOf case final readOf?) {
          expect(await readOf(output.path), 3000);
        }
        expect(harness.sent(), isEmpty, reason: 'nobody sent it yet');

        final take = round(output.path);
        expect(await harness.sender.send(owner, take), isTrue);
        expect(harness.sent(), [(owner, take)]);
      });

      test('a discarded output is dropped', () async {
        final output = FakeGrowingOutput();
        harness.sender.begin(owner, output);
        output
          ..write(1000)
          ..discard();
        await pumpEventQueue();
        if (harness.readOf case final readOf?) {
          expect(await readOf(output.path), 0);
        }
        expect(harness.sent(), isEmpty);
      });

      test(
        'a take cut after its output began is sent from its own file',
        () async {
          final output = FakeGrowingOutput();
          harness.sender.begin(owner, output);
          output
            ..write(1000)
            ..discard();
          final take = round('/recordings/cut.mp4');
          expect(await harness.sender.send(owner, take), isTrue);
          expect(harness.sent(), [(owner, take)]);
        },
      );
    });
  }
}
