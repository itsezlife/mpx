import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_cell.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';

/// What the app's sound does to other apps' sound.
enum SoundStance {
  /// Nothing: both sound.
  mix,

  /// Other apps are asked to get quieter.
  duckOthers,

  /// Other apps pause and may go on after.
  takeBriefly,

  /// Other apps pause for good.
  take;

  /// The one of the two that asks more of other apps.
  SoundStance strongest(SoundStance other) =>
      index >= other.index ? this : other;
}

/// The [SoundStance] of one kind of claim, with what changes it.
@immutable
final class SoundStanceRule {
  /// Creates a rule: [stance], or [whenOff] while [input] is off, or
  /// [atEar] while the claim sounds in the earpiece.
  const SoundStanceRule(this.stance, {this.input, this.whenOff, this.atEar});

  /// The stance when nothing below applies.
  final SoundStance stance;

  /// The switch that turns the rule to [whenOff] while it is off.
  final SoundSwitch? input;

  /// The stance while [input] is off.
  final SoundStance? whenOff;

  /// The stance in the earpiece.
  final SoundStance? atEar;

  /// The stance now.
  SoundStance resolve(SoundInputs inputs, {bool atEar = false}) {
    if (this.atEar case final stance? when atEar) return stance;
    if (input case final input? when !inputs.isOn(input)) {
      return whenOff ?? stance;
    }
    return stance;
  }

  @override
  bool operator ==(Object other) =>
      other is SoundStanceRule &&
      other.stance == stance &&
      other.input == input &&
      other.whenOff == whenOff &&
      other.atEar == atEar;

  @override
  int get hashCode => Object.hash(stance, input, whenOff, atEar);

  @override
  String toString() =>
      'SoundStanceRule(${stance.name}, ${input?.name} off: ${whenOff?.name}, '
      'at the ear: ${atEar?.name})';
}

/// The rows of an arbitration table: what arrives, then what holds.
typedef SoundTable = Map<SoundArrival, Map<SoundKind, SoundCell>>;

/// Who interrupts whom: the table "arriving × holding" of one platform, and
/// what the app's sound does to other apps.
///
/// A pure value. A host replaces the whole of it, one row with [withRow] or
/// one cell with [withCell].
@immutable
final class SoundArbitrationPolicy {
  /// Creates a policy. A pair [table] does not name is
  /// [SoundCell.beside]; a kind [stances] does not name mixes.
  const SoundArbitrationPolicy({
    required this.table,
    this.stances = const {},
    this.pausesOtherTabs = false,
    this.dictation,
  });

  /// The cells.
  final SoundTable table;

  /// What each kind does to other apps.
  final Map<SoundKind, SoundStanceRule> stances;

  /// Whether a start here pauses the app's other tabs and windows.
  final bool pausesOtherTabs;

  /// The kind a dictation files its claim as; null when it files none and so
  /// pauses nothing.
  final SoundKind? dictation;

  /// What happens when [arriving] comes while [holding] holds. Never a
  /// [SoundCell.when]: [inputs] have chosen.
  SoundCell cell(SoundArrival arriving, SoundKind holding, SoundInputs inputs) {
    var cell = table[arriving]?[holding] ?? const SoundCell.beside();
    while (cell is SoundCell$When) {
      cell = inputs.isOn(cell.input) ? cell.on : cell.off;
    }
    return cell;
  }

  /// What [kind] does to other apps, in the earpiece when [atEar].
  SoundStance stanceOf(
    SoundKind kind,
    SoundInputs inputs, {
    bool atEar = false,
  }) => stances[kind]?.resolve(inputs, atEar: atEar) ?? SoundStance.mix;

  /// This policy with one cell replaced.
  SoundArbitrationPolicy withCell(
    SoundArrival arriving,
    SoundKind holding,
    SoundCell cell,
  ) => withRow(arriving, {holding: cell});

  /// This policy with the [cells] of one row replaced; the row's other cells
  /// stay.
  SoundArbitrationPolicy withRow(
    SoundArrival arriving,
    Map<SoundKind, SoundCell> cells,
  ) => copyWith(
    table: {
      ...table,
      arriving: {...?table[arriving], ...cells},
    },
  );

  /// A copy with the given values replaced; [dictation] is replaced only when
  /// given or when [filesNoDictation] is true.
  SoundArbitrationPolicy copyWith({
    SoundTable? table,
    Map<SoundKind, SoundStanceRule>? stances,
    bool? pausesOtherTabs,
    SoundKind? dictation,
    bool filesNoDictation = false,
  }) => SoundArbitrationPolicy(
    table: table ?? this.table,
    stances: stances ?? this.stances,
    pausesOtherTabs: pausesOtherTabs ?? this.pausesOtherTabs,
    dictation: filesNoDictation ? null : dictation ?? this.dictation,
  );
}
