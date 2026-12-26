import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// The contract every [RecordTakeStore] meets; see its documentation.
abstract final class RecordTakeStoreContract {
  /// Runs it as a test group. [create] builds an empty store for each test.
  /// [first] and [second] are two owner keys the store can keep.
  static void run(
    FutureOr<RecordTakeStore> Function() create, {
    Object first = 'first',
    Object second = 'second',
  }) {
    group('RecordTakeStore contract', () {
      late RecordTakeStore store;
      setUp(() async => store = await create());

      const take = RecordedTake(
        path: '/recordings/1',
        kind: RecordKind.voice,
        duration: Duration(milliseconds: 4321),
        waveform: [0, 7, 31],
        trim: RecordTrim(Duration(milliseconds: 100), Duration(seconds: 3)),
        viewOnce: true,
      );
      const round = RecordedTake(
        path: '/recordings/2',
        kind: RecordKind.round,
        duration: Duration(seconds: 2),
      );

      test('gives back every part of a take', () async {
        await store.write(first, take);
        await store.write(second, round);
        expect(await store.read(first), take);
        expect(await store.read(second), round);
      });

      test('keeps one take per owner', () async {
        await store.write(first, take);
        await store.write(first, round);
        expect(await store.read(first), round);
      });

      test('has nothing for an owner without a take', () async {
        expect(await store.read(first), isNull);
        await store.delete(first);
        await store.write(first, take);
        await store.delete(first);
        expect(await store.read(first), isNull);
      });

      test('remembers the kind, apart from the take', () async {
        expect(await store.readKind(first), isNull);
        await store.writeKind(first, RecordKind.round);
        await store.delete(first);
        expect(await store.readKind(first), RecordKind.round);
      });
    });
  }
}
