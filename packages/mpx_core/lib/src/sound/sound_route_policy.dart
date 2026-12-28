import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_claim.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/sound_output.dart';

/// Where claims are heard, which microphone records, and what the phone at
/// the ear does.
@immutable
final class SoundRoutePolicy {
  /// Creates a policy.
  const SoundRoutePolicy({
    this.output = const SoundOutput.system(),
    this.followsChosenOutput = false,
    this.input = const SoundInput.system(),
    this.headsetInputSwitch,
    this.followsChosenInput = false,
    this.nearKinds = const {},
    this.headsetBlocksNear = true,
    this.pausesWhenAway = true,
    this.restartsUnder = Duration.zero,
    this.raiseStarts = const {},
    this.earGain = 0,
    this.playsAtEar = false,
  });

  /// Where a claim without a wish of its own is heard.
  final SoundOutput output;

  /// Whether the output device the user chose ([SoundInputs.outputDevice])
  /// comes before [output].
  final bool followsChosenOutput;

  /// The microphone.
  final SoundInput input;

  /// The switch that turns the microphone to the headset's while it is on;
  /// null when none does.
  final SoundSwitch? headsetInputSwitch;

  /// Whether the microphone the user chose ([SoundInputs.inputDevice]) comes
  /// before [input].
  final bool followsChosenInput;

  /// The kinds the phone at the ear moves to the earpiece, each with the
  /// switch that allows it. Empty where there is no such sensor.
  final Map<SoundKind, SoundSwitch> nearKinds;

  /// Whether a connected headset turns the sensor off.
  final bool headsetBlocksNear;

  /// Whether what sounded at the ear pauses once the phone leaves it; a
  /// recording started there ends into its preview.
  final bool pausesWhenAway;

  /// A player that has played less than this when the phone comes to the ear
  /// starts over. Read by the player, not by the arbiter.
  final Duration restartsUnder;

  /// The switches that all have to be on for a raise to start something while
  /// nothing sounds; empty where a raise never does. A host that asks its user
  /// one question sets them all by it.
  final Set<SoundSwitch> raiseStarts;

  /// How much louder, in decibels, what is heard at the ear plays than the same
  /// on the loudspeaker; 0 leaves it as it is. A player that cannot go over
  /// the file's own level plays at that.
  final double earGain;

  /// What [output] multiplies the volume of a player by, for [earGain].
  double gainOf(SoundOutput output) => output is SoundOutput$Earpiece
      ? math.pow(10, earGain / 20).toDouble()
      : 1;

  /// Whether a raise may start something while nothing sounds.
  bool startsByRaise(SoundInputs inputs, {bool headset = false}) =>
      raiseStarts.isNotEmpty &&
      raiseStarts.every(inputs.isOn) &&
      !(headset && headsetBlocksNear);

  /// Whether a player that is paused plays once the phone comes to the ear,
  /// unless a recording, a call or another app keeps it paused.
  final bool playsAtEar;

  /// Whether the phone at the ear matters to [claim]. A recording follows it
  /// only when it was started there and so wishes for the earpiece: one held
  /// by hand goes on wherever the phone is.
  bool followsNear(
    SoundClaim claim,
    SoundInputs inputs, {
    bool headset = false,
  }) {
    if (headset && headsetBlocksNear) return false;
    if (claim.kind.isRecording && claim.output is! SoundOutput$Earpiece) {
      return false;
    }
    final input = nearKinds[claim.kind];
    return input != null && inputs.isOn(input);
  }

  /// Where [claim] is heard.
  SoundOutput outputOf(
    SoundClaim claim,
    SoundInputs inputs, {
    bool near = false,
    bool headset = false,
  }) {
    if (near && followsNear(claim, inputs, headset: headset)) {
      return const SoundOutput.earpiece();
    }
    if (claim.output is! SoundOutput$System) return claim.output;
    if (inputs.outputDevice case final id? when followsChosenOutput) {
      return SoundOutput.device(id);
    }
    return output;
  }

  /// The microphone that records.
  SoundInput inputOf(SoundInputs inputs) {
    if (inputs.inputDevice case final id? when followsChosenInput) {
      return SoundInput.device(id);
    }
    if (headsetInputSwitch case final input? when inputs.isOn(input)) {
      return const SoundInput.headset();
    }
    return input;
  }

  /// A copy with the given values replaced.
  SoundRoutePolicy copyWith({
    SoundOutput? output,
    bool? followsChosenOutput,
    SoundInput? input,
    SoundSwitch? headsetInputSwitch,
    bool? followsChosenInput,
    Map<SoundKind, SoundSwitch>? nearKinds,
    bool? headsetBlocksNear,
    bool? pausesWhenAway,
    Duration? restartsUnder,
    Set<SoundSwitch>? raiseStarts,
    double? earGain,
    bool? playsAtEar,
  }) => SoundRoutePolicy(
    output: output ?? this.output,
    followsChosenOutput: followsChosenOutput ?? this.followsChosenOutput,
    input: input ?? this.input,
    headsetInputSwitch: headsetInputSwitch ?? this.headsetInputSwitch,
    followsChosenInput: followsChosenInput ?? this.followsChosenInput,
    nearKinds: nearKinds ?? this.nearKinds,
    headsetBlocksNear: headsetBlocksNear ?? this.headsetBlocksNear,
    pausesWhenAway: pausesWhenAway ?? this.pausesWhenAway,
    restartsUnder: restartsUnder ?? this.restartsUnder,
    raiseStarts: raiseStarts ?? this.raiseStarts,
    earGain: earGain ?? this.earGain,
    playsAtEar: playsAtEar ?? this.playsAtEar,
  );
}
