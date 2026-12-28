import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// A [RecordTakeStore] in memory. It keeps the kind per owner key.
final class FakeRecordTakeStore implements RecordTakeStore {
  /// The takes kept now.
  final Map<Object, RecordedTake> takes = {};

  /// The kinds remembered.
  final Map<Object, RecordKind> kinds = {};

  @override
  Future<RecordedTake?> read(Object ownerKey) async => takes[ownerKey];

  @override
  Future<void> write(Object ownerKey, RecordedTake take) async =>
      takes[ownerKey] = take;

  @override
  Future<void> delete(Object ownerKey) async => takes.remove(ownerKey);

  @override
  Future<RecordKind?> readKind(Object ownerKey) async => kinds[ownerKey];

  @override
  Future<void> writeKind(Object ownerKey, RecordKind kind) async =>
      kinds[ownerKey] = kind;
}
