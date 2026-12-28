import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_arbitration_policy.dart';
import 'package:mpx_core/src/sound/sound_holding_policy.dart';
import 'package:mpx_core/src/sound/sound_inputs.dart';
import 'package:mpx_core/src/sound/sound_route_policy.dart';

/// Every rule a sound arbiter follows, as one replaceable value.
@immutable
final class SoundPolicy {
  /// Creates a policy.
  const SoundPolicy({
    required this.arbitration,
    this.holding = const SoundHoldingPolicy(),
    this.routes = const SoundRoutePolicy(),
    this.switches = const {},
  });

  /// Who interrupts whom.
  final SoundArbitrationPolicy arbitration;

  /// How long the sound is held, and what it returns to.
  final SoundHoldingPolicy holding;

  /// Where claims are heard.
  final SoundRoutePolicy routes;

  /// What a switch is while the host's [SoundInputs] do not name it; off when
  /// it is not here either.
  final Map<SoundSwitch, bool> switches;

  /// A copy with the given values replaced.
  SoundPolicy copyWith({
    SoundArbitrationPolicy? arbitration,
    SoundHoldingPolicy? holding,
    SoundRoutePolicy? routes,
    Map<SoundSwitch, bool>? switches,
  }) => SoundPolicy(
    arbitration: arbitration ?? this.arbitration,
    holding: holding ?? this.holding,
    routes: routes ?? this.routes,
    switches: switches ?? this.switches,
  );
}
