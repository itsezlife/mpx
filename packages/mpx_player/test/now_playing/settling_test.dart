import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/src/now_playing/linux/settling.dart';

void main() {
  test('a job that fails is reported, and runs again when asked', () async {
    final events = RecordingDiagnostics.install();
    var runs = 0;
    final settling = Settling(() async {
      if (++runs == 1) throw StateError('no bus');
    })..ask();
    await settling.settled;
    expect(events.events, [
      isMpxEvent(
        level: MpxEventLevel.warning,
        op: PlayerOp.panelNotShown,
        error: isStateError,
      ),
    ]);
    expect(events.events.single.stackTrace, isNotNull);
    settling.ask();
    await settling.settled;
    expect(runs, 2);
    expect(events.events, hasLength(1));
  });
}
