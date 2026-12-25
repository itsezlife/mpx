import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_editor/mpx_editor.dart';

// The shipped scenarios' tools, cell by cell. Columns are the tools in the
// order of `EditTool`:
//
//   crop   frame wheel turn mirror ratios
//   colour adjust blur curves
//   layers brush shapes text stickers
//   video  trim mute quality cover
//   cutout
//
// A digit is a tool on by default and a letter one that is off, by the stage
// that brings it: 1 a photos, 2 b videos, 3 c colour on videos, 4 d animated
// content. `x` is a tool the platform's row names and no stage brings; `.` one
// it does not name.
const _cells = '''
attach android photo        11111 111 1111 ..1. .
attach android video        22222 3.3 2222 2222 .
attach android animation    22222 3.3 2222 2... .
attach iOS photo            11111 111 1111 ..1. .
attach iOS video            2.222 3x3 2222 2222 .
attach iOS animation        2.222 3x3 2222 .... .
attach macOS photo          1a111 aaa 1111 .... .
attach macOS video          2.22. c.. b.bb 2222 .
attach macOS cover          1a11. aaa 1111 .... .
attach desktop photo        1a111 aaa 1111 .... .
attach desktop video        x.xx. x.. x.xx xxxx .
attach desktop cover        1a11. aaa 1111 .... .
attach web photo            11111 1aa 1a11 .... .
attach web video            xxxxx x.. x.xx xxxx .

replace android photo       11111 111 1111 ..1. .
replace android video       22222 3.3 2222 2222 .
replace android animation   22222 3.3 2222 2... .
replace iOS photo           11111 111 1111 ..1. .
replace iOS video           2.222 3x3 2222 2222 .
replace iOS animation       2.222 3x3 2222 .... .
replace macOS photo         1a111 aaa 1111 .... .
replace macOS cover         1a11. aaa 1111 .... .
replace desktop photo       1a111 aaa 1111 .... .
replace desktop cover       1a11. aaa 1111 .... .
replace web photo           11111 1aa 1a11 .... .
replace web video           xxxxx x.. x.xx xxxx .

avatar android photo        1.11. 111 1111 .... .
avatar android video        2.22. 3.3 2222 2..2 .
avatar iOS photo            1.11. 111 1111 .... .
avatar iOS video            2.22. 3.3 2222 2... .
avatar macOS photo          1a11. aaa 1111 .... .
avatar macOS video          2.22. c.. b.bb 2222 .
avatar desktop photo        1a11. aaa 1111 .... .
avatar desktop video        x.xx. x.. x.xx xxxx .
avatar web photo            1111. 1aa 1a11 .... .
avatar web video            ..... ... .... x... .

avatarCropOnly android photo 1.11. ... .... .... .
avatarCropOnly iOS photo     1.11. ... .... .... .
avatarCropOnly macOS photo   1.11. ... .... .... .
avatarCropOnly desktop photo 1.11. ... .... .... .
avatarCropOnly web photo     1.11. ... .... .... .

sticker android photo       1.... 111 1111 .... 1
sticker iOS photo           1.... 1.1 1111 .... 1
sticker iOS video           4.... 4.4 4444 4... .
sticker macOS photo         1a11. aaa 1111 .... a
sticker macOS video         ..... ... .... 4... .
sticker desktop photo       1a11. aaa 1111 .... a
sticker desktop video       ..... ... .... x... .
sticker web photo           1111. 1aa 1a11 .... a

wallpaper android photo     11111 111 1111 .... .
wallpaper iOS photo         ..... 1.1 .... .... .
wallpaper macOS photo       1a111 aaa 1111 .... .
wallpaper desktop photo     1a111 aaa 1111 .... .
wallpaper web photo         11111 1aa 1a11 .... .
''';

const _scenarios = [
  EditScenario.attach,
  EditScenario.replace,
  EditScenario.avatar,
  EditScenario.avatarCropOnly,
  EditScenario.sticker,
  EditScenario.wallpaper,
];

typedef _Cell = ({String scenario, EditPlatform platform, EditSourceKind kind});

Map<_Cell, String> _parse() => {
  for (final line in _cells.split('\n'))
    if (line.trim().split(RegExp(' +')) case [
      final scenario,
      final platform,
      final kind,
      ...final tools,
    ])
      (
        scenario: scenario,
        platform: EditPlatform.values.byName(platform),
        kind: EditSourceKind.values.byName(kind),
      ): tools
          .join(),
};

/// The tools of [row] marked by one of the first [stage] characters of
/// [marks].
Set<EditTool> _marked(String row, String marks, int stage) => {
  for (final (i, tool) in EditTool.values.indexed)
    if (marks.substring(0, stage).contains(row[i])) tool,
};

void main() {
  final cells = _parse();

  test('the table names every tool in every cell', () {
    expect(cells, hasLength(54));
    for (final MapEntry(:key, :value) in cells.entries) {
      expect(value, hasLength(EditTool.values.length), reason: '$key');
    }
  });

  for (final scenario in _scenarios) {
    test('${scenario.name}: every cell at every stage', () {
      for (final platform in EditPlatform.values) {
        for (final kind in EditSourceKind.values) {
          final cell = (
            scenario: scenario.name,
            platform: platform,
            kind: kind,
          );
          final row = cells[cell] ?? '.' * EditTool.values.length;
          for (final landed in EditStage.values) {
            final access = scenario.tools.accessOn(
              platform,
              kind,
              landed: landed,
            );
            final on = _marked(row, '1234', landed.index + 1);
            final off = _marked(row, 'abcd', landed.index + 1);

            expect(access.defaults, on, reason: '$cell on, ${landed.name}');
            expect(access.can, {
              ...on,
              ...off,
            }, reason: '$cell can, ${landed.name}');
          }
        }
      }
    });
  }

  test('what is shipped has colour on videos, and nothing after it', () {
    const shipped = '123';
    for (final scenario in _scenarios) {
      for (final platform in EditPlatform.values) {
        final policy = EditPolicy.forEnvironment(
          EditEnvironment(
            platform: platform,
            width: EditWidthClass.narrow,
            input: EditInputClass.touch,
          ),
        );
        final everything = policy.copyWith(turnedOn: {...EditTool.values});
        for (final kind in EditSourceKind.values) {
          final cell = (
            scenario: scenario.name,
            platform: platform,
            kind: kind,
          );
          final row = cells[cell] ?? '.' * EditTool.values.length;
          final on = _marked(row, shipped, shipped.length);

          expect(policy.toolsFor(scenario, kind), on, reason: '$cell');
          expect(everything.toolsFor(scenario, kind), {
            ...on,
            ..._marked(row, 'abc', shipped.length),
          }, reason: '$cell, all turned on');
        }
      }
    }
  });

  test('a tool out of reach is still named by its platform\'s row', () {
    for (final MapEntry(key: cell, value: row) in cells.entries) {
      final tools = _scenarios
          .firstWhere((scenario) => scenario.name == cell.scenario)
          .tools;
      final named = switch (cell.platform) {
        EditPlatform.android => tools.android,
        EditPlatform.iOS => tools.iOS,
        EditPlatform.macOS || EditPlatform.desktop => tools.desktop,
        EditPlatform.web => tools.web,
      }[cell.kind]!;

      expect(
        {...named.on, ...named.off},
        {
          for (final (i, tool) in EditTool.values.indexed)
            if (row[i] != '.') tool,
        },
        reason: '$cell',
      );
    }
  });
}
