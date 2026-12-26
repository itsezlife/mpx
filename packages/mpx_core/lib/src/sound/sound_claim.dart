import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// What a participant files with a `SoundArbiter` to sound or to record.
@immutable
final class SoundClaim {
  /// Creates a claim. [needsMicrophone] follows the [kind] when not given.
  const SoundClaim(
    this.kind, {
    this.output = const SoundOutput.system(),
    this.outlivesScreen = false,
    this.outlivesForeground = false,
    bool? needsMicrophone,
  }) : _needsMicrophone = needsMicrophone;

  /// What the claim is for.
  final SoundKind kind;

  final bool? _needsMicrophone;

  /// Whether it takes the microphone.
  bool get needsMicrophone => _needsMicrophone ?? kind.usesMicrophone;

  /// Where it wishes to be heard.
  final SoundOutput output;

  /// Whether it goes on while the screen is off.
  final bool outlivesScreen;

  /// Whether it goes on while the app is in the background.
  final bool outlivesForeground;

  @override
  bool operator ==(Object other) =>
      other is SoundClaim &&
      other.kind == kind &&
      other.needsMicrophone == needsMicrophone &&
      other.output == output &&
      other.outlivesScreen == outlivesScreen &&
      other.outlivesForeground == outlivesForeground;

  @override
  int get hashCode => Object.hash(
    kind,
    needsMicrophone,
    output,
    outlivesScreen,
    outlivesForeground,
  );

  @override
  String toString() => 'SoundClaim(${kind.name}, $output)';
}
