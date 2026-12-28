import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_speech.dart';

/// What a [RecordTextSink] contract run needs.
final class RecordTextSinkHarness {
  /// Creates a harness around [sink].
  const RecordTextSinkHarness({
    required this.sink,
    required this.kept,
    required this.sent,
    this.refuse,
  });

  /// The sink under test.
  final RecordTextSink sink;

  /// The texts in the fields so far, with whose they are.
  final FutureOr<List<(Object, String)>> Function() kept;

  /// The texts sent so far, with whose they are.
  final FutureOr<List<(Object, String)>> Function() sent;

  /// Makes the host take no text from now on.
  final void Function()? refuse;
}

/// The contract every [RecordTextSink] meets; see its documentation.
abstract final class RecordTextSinkContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test.
  static void run(FutureOr<RecordTextSinkHarness> Function() create) {
    group('RecordTextSink contract', () {
      late RecordTextSinkHarness harness;
      setUp(() async => harness = await create());

      test('puts a text into its owner field, and sends nothing', () async {
        harness.sink
          ..keep('first', 'one')
          ..keep('second', 'two');
        expect(await harness.kept(), [('first', 'one'), ('second', 'two')]);
        expect(await harness.sent(), isEmpty);
      });

      test('sends a text, and leaves the field', () async {
        expect(await harness.sink.send('first', 'one'), isTrue);
        expect(await harness.sent(), [('first', 'one')]);
        expect(await harness.kept(), isEmpty);
      });

      test('says when it takes none', () async {
        final refuse = harness.refuse;
        if (refuse == null) return markTestSkipped('takes everything');
        refuse();
        expect(await harness.sink.send('first', 'one'), isFalse);
        expect(await harness.sent(), isEmpty);
      });
    });
  }
}
