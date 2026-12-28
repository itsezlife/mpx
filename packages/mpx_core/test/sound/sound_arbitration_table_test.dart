import 'package:mpx_core/src/sound/sound_cell.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';
import 'package:mpx_core/src/sound/sound_policy.dart';
import 'package:mpx_core/src/sound/sound_verdict.dart';
import 'package:test/test.dart';

import 'arbitration_matrices.dart';

const _half = Duration(milliseconds: 500);

/// What each code of the matrices stands for.
const Map<String, SoundCell> _codes = {
  '+': SoundCell.beside(),
  'p': SoundCell.pause(),
  'pp': SoundCell.pause(SoundAfter.comesBackPlaying),
  'pb': SoundCell.pause(SoundAfter.comesBackPaused),
  's': SoundCell.stop(),
  's500': SoundCell.stop(fade: _half),
  'd5': SoundCell.duck(0.05, down: _half, up: _half),
  'd20': SoundCell.duck(0.2),
  'n20': SoundCell.duck(0.2, down: Duration(milliseconds: 150), up: _half),
  'e5': SoundCell.enterDucked(0.05, down: _half, up: _half),
  'w': SoundCell.wait(),
  'xm': SoundCell.refuse(SoundRefusal.microphoneTaken),
  'xc': SoundCell.refuse(SoundRefusal.callInProgress),
};

const _pauses = SoundInputs(switches: {SoundSwitch.pauseWhileRecording: true});
const _records = SoundInputs(
  switches: {SoundSwitch.pauseWhileRecording: false},
);

/// One cell of a matrix.
final class _Case {
  _Case(this.values, this.arriving, this.holding, String cell)
    : code = cell.split(' ').first,
      row = cell.split(' ').last;

  final String values;
  final SoundArrival arriving;
  final SoundKind holding;
  final String code;
  final String row;

  String get name =>
      '$values: ${(arriving as Enum).name} over ${holding.name} is $code '
      '($row)';

  bool holdsIn(SoundPolicy policy) {
    final [on, ...off] = code.split('/');
    final table = policy.arbitration;
    return table.cell(arriving, holding, _pauses) == _codes[on]! &&
        table.cell(arriving, holding, _records) ==
            _codes[off.isEmpty ? on : off.single]!;
  }

  static final Map<String, SoundArrival> _arrivals = {
    ...SoundKind.values.asNameMap(),
    ...SoundSystemEvent.values.asNameMap(),
  };

  static List<_Case> of(String matrix) => [
    for (final line in matrix.trim().split('\n'))
      if (line.split(' | ') case [final values, final arriving, ...final cells])
        for (final (index, cell) in cells.indexed)
          _Case(
            values,
            _arrivals[arriving]!,
            SoundKind.values.byName(ArbitrationMatrices.columns[index]),
            cell,
          ),
  ];
}

const Map<SoundPlatform, String> _matrices = {
  SoundPlatform.android: ArbitrationMatrices.android,
  SoundPlatform.ios: ArbitrationMatrices.ios,
  SoundPlatform.desktop: ArbitrationMatrices.desktop,
  SoundPlatform.web: ArbitrationMatrices.web,
};

void main() {
  for (final MapEntry(key: platform, value: matrix) in _matrices.entries) {
    final cases = _Case.of(matrix);

    group('${platform.name}:', () {
      for (final cell in cases) {
        test(cell.name, () {
          expect(cell.holdsIn(SoundPolicies.of(platform)), isTrue);
        });
      }

      test('the table names every pair', () {
        expect(
          {for (final cell in cases) (cell.arriving, cell.holding)},
          {
            for (final arriving in <SoundArrival>[
              ...SoundKind.values,
              ...SoundSystemEvent.values,
            ])
              for (final holding in SoundKind.holding) (arriving, holding),
          },
        );
      });

      test('a changed cell fails its own case and no other', () {
        final preset = SoundPolicies.of(platform);
        for (final changed in cases) {
          final policy = preset.copyWith(
            arbitration: preset.arbitration.withCell(
              changed.arriving,
              changed.holding,
              const SoundCell.duck(0.42),
            ),
          );
          expect(
            [
              for (final cell in cases)
                if (!cell.holdsIn(policy)) cell.name,
            ],
            [changed.name],
          );
        }
      });
    });

    group('${platform.name}, video only:', () {
      final videoOnly = _Case.of(ArbitrationMatrices.videoOnly);
      for (final cell in videoOnly) {
        test(cell.name, () {
          expect(cell.holdsIn(SoundPolicies.videoOnly(platform)), isTrue);
        });
      }

      test('every other cell is the platform preset', () {
        final changed = {
          for (final cell in videoOnly) (cell.arriving, cell.holding),
        };
        final policy = SoundPolicies.videoOnly(platform);
        for (final cell in cases) {
          if (changed.contains((cell.arriving, cell.holding))) continue;
          expect(cell.holdsIn(policy), isTrue, reason: cell.name);
        }
      });
    });
  }
}
