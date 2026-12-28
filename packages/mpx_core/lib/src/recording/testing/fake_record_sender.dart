import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/recording/growing_output.dart';
import 'package:mpx_core/src/recording/record_seams.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';

/// A [RecordSender] that keeps what it is given and reads a growing output as
/// an early upload would.
final class FakeRecordSender implements RecordSender {
  /// Creates a sender.
  FakeRecordSender({this.takesEverything = true});

  /// Whether [send] takes what it is given.
  bool takesEverything;

  /// When set, [send] answers only once this completes.
  Future<void>? gate;

  /// The takes handed over, oldest first.
  final List<(Object, RecordedTake)> sent = [];

  final Map<String, int> _read = {};
  final Set<GrowingOutput> _following = {};

  /// How much of the output at [path] was read; 0 once it was discarded.
  int readOf(String path) => _read[path] ?? 0;

  /// The outputs still followed.
  int get following => _following.length;

  @override
  void begin(Object ownerKey, GrowingOutput output) {
    if (!_following.add(output)) return;
    late final VoidCallback follow;
    void end() {
      output.state.removeListener(follow);
      _following.remove(output);
    }

    follow = () {
      switch (output.state.value) {
        case GrowingOutputState$Growing(:final written):
          _read[output.path] = written;
        case GrowingOutputState$Finished(:final length):
          _read[output.path] = length;
          end();
        case GrowingOutputState$Discarded():
          _read.remove(output.path);
          end();
      }
    };
    output.state.addListener(follow);
    follow();
  }

  @override
  Future<bool> send(Object ownerKey, RecordedTake take) async {
    await gate;
    if (!takesEverything) return false;
    sent.add((ownerKey, take));
    return true;
  }
}

/// A [GrowingOutput] a test writes by hand.
final class FakeGrowingOutput implements GrowingOutput {
  /// Creates an output with nothing written.
  FakeGrowingOutput({this.path = '/recordings/growing.mp4'});

  @override
  final String path;

  final ValueNotifier<GrowingOutputState> _state = ValueNotifier(
    const GrowingOutputState.growing(0),
  );

  @override
  ValueListenable<GrowingOutputState> get state => _state;

  /// Says that the bytes up to [written] stand.
  void write(int written) => _set(GrowingOutputState.growing(written));

  /// Ends the file at [length] bytes.
  void finish(int length) => _set(GrowingOutputState.finished(length));

  /// Drops the file.
  void discard() => _set(const GrowingOutputState.discarded());

  void _set(GrowingOutputState state) {
    if (_state.value is GrowingOutputState$Growing) _state.value = state;
  }
}
