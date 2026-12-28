import 'package:mpx_core/src/recording/record_gesture_event.dart';
import 'package:mpx_core/src/recording/record_gesture_policies.dart';
import 'package:mpx_core/src/recording/record_phase.dart';
import 'package:mpx_core/src/recording/recorded_take.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';
import 'package:test/test.dart';

import 'record_gesture_rig.dart';

/// The table: what each trigger gives, by platform. `x` where the platform has
/// no such state.
///
/// id | state and trigger | Android | iOS | desktop | web | rows
const _table = '''
G-01 | idle: press | - | - | - | - | R-17
G-02 | idle, one kind: press | start | - | - | - | R-17
G-03 | waiting: the hold is over | start | start | start | menu? | R-17 R-18
G-04 | waiting, one kind: the hold is over | - | start | start | - | R-17 R-18
G-05 | waiting: release | other hold! | other hold! | other kind! | start lock | R-18
G-06 | pressed, one kind: release at 50 ms | send hold! | hold! | hold! | start lock | R-18 R-22 R-43
G-07 | waiting: release with a flick left | other hold! | - | other kind! | start lock | R-18
G-08 | waiting: release with a flick up, then the hold is over | other hold! | start lock | other kind! | start lock | R-32
G-09 | waiting: slid past cancel, then the hold is over | start | - | start | menu? | R-30
G-10 | waiting: slid past the lock, then the hold is over | start | start lock | start | menu? | R-32
G-11 | waiting: the touch is taken, then the hold is over | - | - | - | - | R-33
G-12 | waiting: release outside | other hold! | other hold! | - | - | R-18
G-13 | idle: a second press inside 400 ms, held | start | - | start | menu? | R-21
G-14 | idle: press with the second button | - | - | - | menu? | R-18
G-20 | starting: release | send | send | send | - | R-21
G-21 | starting: slid past cancel | cancel | cancel | - | - | R-30
G-22 | starting: slid past the lock | lock | lock | lock | - | R-32
G-23 | starting: the touch is taken | cancel | cancel | cancel | - | R-24 R-33
G-24 | starting: another press and release | - | - | - | - | R-21
G-25 | starting: a tap on cancel | cancel | cancel | cancel | cancel | R-35
G-30 | held: release in place | send | send | send | x | R-29
G-31 | held: slid just short of cancel | - | - | - | x | R-30
G-32 | held: slid the way to cancel | cancel | cancel | - | x | R-30
G-33 | held: release past where a release cancels | cancel | cancel | cancel | x | R-31
G-34 | held: release just short of it | send | send | send | x | R-31
G-35 | held: release with a flick left | send | cancel | send | x | R-31
G-36 | held: slid just short of the lock | - | - | - | x | R-32
G-37 | held: slid the way to the lock | lock | lock | lock | x | R-32
G-38 | held: slid the way to the lock and 0.4 to cancel | - | lock | lock | x | R-32
G-39 | held: release 70 up | send | lock | send | x | R-32
G-40 | held: release with a flick up | send | lock | send | x | R-32
G-41 | held: release 105 left and 107 up | cancel | lock | send | x | R-31 R-32
G-42 | held: the touch is taken in place | lock | lock | lock | x | R-33
G-43 | held: the touch is taken at 0.5 to cancel | cancel | lock | lock | x | R-33
G-44 | held: release 200 ms after the press | send | send | send other kind! | x | R-18
G-45 | held: another press | - | - | - | x | R-21
G-46 | held: a tap on cancel | cancel | cancel | cancel | x | R-35
G-47 | held: dismiss key | - | - | discard? | x | R-37
G-48 | held: submit key | - | - | - | x | R-37
G-49 | held: a tap on pause | - | - | - | x | R-36
G-50 | locked: press | send | send | - | - | R-34
G-51 | locked: and its release | - | - | send | send | R-34
G-52 | locked: release outside | - | - | - | - | R-34
G-53 | locked: a tap on cancel | cancel | cancel | cancel | cancel | R-35
G-54 | locked: a tap on pause | preview | preview | preview | preview | R-36
G-55 | locked: submit key | - | - | send | - | R-34 R-37
G-56 | locked: dismiss key | - | - | discard? | - | R-37
G-60 | preview: click | send | send | send | send | R-34
G-61 | preview: a tap on cancel | cancel | cancel | cancel | cancel | R-35
G-62 | preview: a tap on pause | resume | resume | resume | resume | R-48
G-63 | preview: preview key | - | - | play? | - | R-37
G-64 | preview: submit key | - | - | send | - | R-37
G-65 | preview: dismiss key | - | - | discard? | - | R-37
G-66 | paused: click, cancel, pause, preview key, submit, dismiss | send cancel resume | send cancel resume | send cancel resume send discard? | send cancel resume | R-47
G-70 | finishing: click, taps and keys | - | - | - | - | R-41
G-80 | idle: voice key | - | - | start lock | - | R-37
G-81 | idle, round next: voice key | - | - | other start lock | - | R-37
G-82 | idle: round key | - | - | other start lock | - | R-37
G-83 | idle, one kind: round key | - | - | - | - | R-20 R-37
G-84 | any but idle: record keys | - | - | - | - | R-21
G-85 | any: keys that repeat | - | - | - | - | R-37
''';

/// How to get to each state and pull its trigger. A scenario clears what was
/// said on the way.
final Map<String, void Function(RecordGestureRig rig)> _scenarios = {
  'G-01': (rig) => rig.down(),
  'G-02': (rig) => rig
    ..canSwitchKind = false
    ..down(),
  'G-03': (rig) => rig
    ..down()
    ..pass(1000),
  'G-04': (rig) {
    rig
      ..canSwitchKind = false
      ..down()
      ..intents.clear()
      ..pass(1000);
  },
  'G-05': (rig) => rig.click(),
  'G-06': (rig) {
    rig
      ..canSwitchKind = false
      ..down();
    if (rig.said == 'start') rig.phase = RecordGestureRig.starting;
    rig
      ..pass(50)
      ..release();
  },
  'G-07': (rig) => rig
    ..down()
    ..pass(50)
    ..release(left: 30, leftSpeed: 500),
  'G-08': (rig) => rig
    ..down()
    ..pass(50)
    ..release(up: 30, upSpeed: 500)
    ..pass(1000),
  'G-09': (rig) => rig
    ..down()
    ..pass(50)
    ..move(left: 160)
    ..pass(1000),
  'G-10': (rig) => rig
    ..down()
    ..pass(50)
    ..move(up: 120)
    ..pass(1000),
  'G-11': (rig) => rig
    ..down()
    ..pass(50)
    ..steal()
    ..pass(1000),
  'G-12': (rig) => rig.click(isInside: false),
  'G-13': (rig) => rig
    ..click()
    ..pass(100)
    ..intents.clear()
    ..down()
    ..pass(1000),
  'G-14': (rig) => rig
    ..down(isSecondary: true)
    ..pass(1000)
    ..release(),
  'G-20': (rig) => rig
    ..holdStarting()
    ..release(),
  'G-21': (rig) => rig
    ..holdStarting()
    ..move(left: 150),
  'G-22': (rig) => rig
    ..holdStarting()
    ..move(up: 110),
  'G-23': (rig) => rig
    ..holdStarting()
    ..steal(),
  'G-24': (rig) => rig
    ..phase = RecordGestureRig.starting
    ..click(),
  'G-25': (rig) => rig
    ..holdStarting()
    ..tap(RecordButton.cancel),
  'G-30': (rig) => rig
    ..hold()
    ..release(),
  'G-31': (rig) => rig
    ..hold()
    ..move(left: rig.cancelWay - 1),
  'G-32': (rig) => rig
    ..hold()
    ..move(left: rig.cancelWay, isInside: false),
  'G-33': (rig) => rig
    ..hold()
    ..release(left: rig.releaseWay + 1, isInside: false),
  'G-34': (rig) => rig
    ..hold()
    ..release(left: rig.releaseWay - 1),
  'G-35': (rig) => rig
    ..hold()
    ..release(left: 10, leftSpeed: 401),
  'G-36': (rig) => rig
    ..hold()
    ..move(up: rig.lockWay - 1),
  'G-37': (rig) => rig
    ..hold()
    ..move(up: rig.lockWay),
  'G-38': (rig) => rig
    ..hold()
    ..move(up: rig.lockWay, left: rig.cancelWay * 0.4),
  'G-39': (rig) => rig
    ..hold()
    ..release(up: 70),
  'G-40': (rig) => rig
    ..hold()
    ..release(up: 10, upSpeed: 401),
  'G-41': (rig) => rig
    ..hold()
    ..release(left: 105, up: 107),
  'G-42': (rig) => rig
    ..hold()
    ..steal(),
  'G-43': (rig) => rig
    ..hold()
    ..move(left: rig.cancelWay * 0.5)
    ..steal(),
  'G-44': (rig) {
    rig
      ..down()
      ..pass(200)
      ..phase = RecordGestureRig.held
      ..intents.clear()
      ..release();
  },
  'G-45': (rig) => rig
    ..hold()
    ..down(),
  'G-46': (rig) => rig
    ..hold()
    ..tap(RecordButton.cancel),
  'G-47': (rig) => rig
    ..hold()
    ..key(RecordKey.dismiss),
  'G-48': (rig) => rig
    ..hold()
    ..key(RecordKey.submit),
  'G-49': (rig) => rig
    ..hold()
    ..tap(RecordButton.pause),
  'G-50': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..down(),
  'G-51': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..down()
    ..intents.clear()
    ..release(),
  'G-52': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..down()
    ..intents.clear()
    ..release(isInside: false),
  'G-53': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..tap(RecordButton.cancel),
  'G-54': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..tap(RecordButton.pause),
  'G-55': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..key(RecordKey.submit),
  'G-56': (rig) => rig
    ..phase = RecordGestureRig.locked
    ..key(RecordKey.dismiss),
  'G-60': (rig) => rig
    ..phase = RecordGestureRig.preview
    ..click(),
  'G-61': (rig) => rig
    ..phase = RecordGestureRig.preview
    ..tap(RecordButton.cancel),
  'G-62': (rig) => rig
    ..phase = RecordGestureRig.preview
    ..tap(RecordButton.pause),
  'G-63': (rig) => rig
    ..phase = RecordGestureRig.preview
    ..key(RecordKey.togglePreview),
  'G-64': (rig) => rig
    ..phase = RecordGestureRig.preview
    ..key(RecordKey.submit),
  'G-65': (rig) => rig
    ..phase = RecordGestureRig.preview
    ..key(RecordKey.dismiss),
  'G-66': (rig) => rig
    ..phase = RecordGestureRig.paused
    ..click()
    ..tap(RecordButton.cancel)
    ..tap(RecordButton.pause)
    ..key(RecordKey.togglePreview)
    ..key(RecordKey.submit)
    ..key(RecordKey.dismiss),
  'G-70': (rig) => rig
    ..phase = RecordGestureRig.finishing
    ..click()
    ..tap(RecordButton.cancel)
    ..tap(RecordButton.pause)
    ..everyKey(),
  'G-80': (rig) => rig.key(RecordKey.recordVoice),
  'G-81': (rig) => rig
    ..phase = const RecordPhase.idle(kind: RecordKind.round)
    ..key(RecordKey.recordVoice),
  'G-82': (rig) => rig.key(RecordKey.recordRound),
  'G-83': (rig) => rig
    ..canSwitchKind = false
    ..key(RecordKey.recordRound),
  'G-84': (rig) {
    for (final phase in _live) {
      rig
        ..phase = phase
        ..key(RecordKey.recordVoice)
        ..key(RecordKey.recordRound);
    }
  },
  'G-85': (rig) {
    for (final phase in [RecordGestureRig.idle, ..._live]) {
      rig
        ..phase = phase
        ..everyKey(isRepeat: true);
    }
  },
};

const List<RecordPhase> _live = [
  RecordGestureRig.starting,
  RecordGestureRig.held,
  RecordGestureRig.locked,
  RecordGestureRig.paused,
  RecordGestureRig.preview,
  RecordGestureRig.finishing,
];

/// The numbers of V-09, written again: a changed preset has to be changed
/// here too.
extension on RecordGestureRig {
  double get cancelWay => switch (policy) {
    RecordGesturePolicies.android => 140,
    RecordGesturePolicies.ios => 150,
    _ => 300,
  };

  double get releaseWay => switch (policy) {
    RecordGesturePolicies.android => 77,
    RecordGesturePolicies.ios => 100,
    _ => 300,
  };

  double get lockWay => switch (policy) {
    RecordGesturePolicies.android => 57,
    RecordGesturePolicies.ios => 110,
    _ => 80,
  };

  void everyKey({bool isRepeat = false}) {
    for (final each in RecordKey.values) {
      key(each, isRepeat: isRepeat);
    }
  }
}

void main() {
  const platforms = [
    SoundPlatform.android,
    SoundPlatform.ios,
    SoundPlatform.desktop,
    SoundPlatform.web,
  ];
  final rows = [
    for (final line in _table.trim().split('\n'))
      line.split('|').map((cell) => cell.trim()).toList(),
  ];

  test('every row has a scenario, and every scenario a row', () {
    expect(_scenarios.keys, unorderedEquals(rows.map((row) => row.first)));
  });

  for (final [id, what, ...cells, sources] in rows) {
    for (final (at, platform) in platforms.indexed) {
      final cell = cells[at];
      if (cell == 'x') continue;
      for (final input in RecordInputClass.values) {
        test('V-08 V-09 $id ($sources) ${platform.name}, ${input.name}: '
            '$what gives $cell', () {
          final rig = RecordGestureRig(
            RecordGesturePolicies.of(platform),
            input: input,
          );
          _scenarios[id]!(rig);
          expect(rig.said, cell);
        });
      }
    }
  }
}
