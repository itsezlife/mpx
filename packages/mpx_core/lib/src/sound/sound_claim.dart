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
    bool? needsMicrophone,
  }) : _needsMicrophone = needsMicrophone;

  /// What the claim is for.
  final SoundKind kind;

  final bool? _needsMicrophone;

  /// Whether it takes the microphone.
  bool get needsMicrophone => _needsMicrophone ?? kind.usesMicrophone;

  /// Where it wishes to be heard.
  final SoundOutput output;

  @override
  bool operator ==(Object other) =>
      other is SoundClaim &&
      other.kind == kind &&
      other.needsMicrophone == needsMicrophone &&
      other.output == output;

  @override
  int get hashCode => Object.hash(kind, needsMicrophone, output);

  @override
  String toString() => 'SoundClaim(${kind.name}, $output)';
}
