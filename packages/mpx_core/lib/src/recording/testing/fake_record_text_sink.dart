import 'package:mpx_core/src/recording/record_speech.dart';

/// A [RecordTextSink] that keeps what it is given.
final class FakeRecordTextSink implements RecordTextSink {
  /// Creates a sink.
  FakeRecordTextSink({this.takesEverything = true});

  /// Whether [send] takes what it is given.
  bool takesEverything;

  /// What [send] fails with; null for an answer.
  Error? sendError;

  /// The texts put into a field, oldest first.
  final List<(Object, String)> kept = [];

  /// The texts sent, oldest first.
  final List<(Object, String)> sent = [];

  @override
  void keep(Object ownerKey, String text) => kept.add((ownerKey, text));

  @override
  Future<bool> send(Object ownerKey, String text) async {
    if (sendError case final error?) throw error;
    if (takesEverything) sent.add((ownerKey, text));
    return takesEverything;
  }
}
