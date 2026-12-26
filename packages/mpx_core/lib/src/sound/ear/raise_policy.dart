import 'package:meta/meta.dart';
import 'package:mpx_core/src/sound/sound_policies.dart';

/// When readings of the phone's motion count as raising it to the ear.
@immutable
final class RaiseMotionRule {
  /// Creates a rule.
  const RaiseMotionRule({
    this.strength = 15,
    this.count = 6,
    this.weakAllowed = 10,
    this.lasts = const Duration(seconds: 1),
    this.holdsFor = const Duration(milliseconds: 60),
    this.countsUpright = true,
    this.uprightAbove = 2.5,
    this.tiltedAbove = 1.5,
    this.facingBelow = 4,
  });

  /// How hard a reading has to push along gravity to count: the product of the
  /// two accelerations.
  final double strength;

  /// How many readings one way, and then the other, make a raise.
  final int count;

  /// How many weak readings may come between the two ways before it starts
  /// over.
  final int weakAllowed;

  /// How long a raise that was made waits for the ear.
  final Duration lasts;

  /// How long the phone counts as raised after the last reading that said so.
  final Duration holdsFor;

  /// Whether a phone held as at the ear counts as raised without the motion.
  final bool countsUpright;

  /// Held so, gravity along the screen is above this…
  final double uprightAbove;

  /// …across it, either way, above this…
  final double tiltedAbove;

  /// …and out of it, either way, below this.
  final double facingBelow;

  /// A copy with the given values replaced.
  RaiseMotionRule copyWith({
    double? strength,
    int? count,
    int? weakAllowed,
    Duration? lasts,
    Duration? holdsFor,
    bool? countsUpright,
    double? uprightAbove,
    double? tiltedAbove,
    double? facingBelow,
  }) => RaiseMotionRule(
    strength: strength ?? this.strength,
    count: count ?? this.count,
    weakAllowed: weakAllowed ?? this.weakAllowed,
    lasts: lasts ?? this.lasts,
    holdsFor: holdsFor ?? this.holdsFor,
    countsUpright: countsUpright ?? this.countsUpright,
    uprightAbove: uprightAbove ?? this.uprightAbove,
    tiltedAbove: tiltedAbove ?? this.tiltedAbove,
    facingBelow: facingBelow ?? this.facingBelow,
  );
}

/// How a phone brought to the ear is told, and what is read for it. Whether it
/// may do anything is the arbiter's: `SoundRoutePolicy.nearKinds`,
/// `SoundRoutePolicy.raiseStarts` and the user's switches.
///
/// The presets are plain values; replace a part with [copyWith] or write
/// another.
@immutable
final class RaisePolicy {
  /// Creates a policy.
  const RaisePolicy({
    this.isOn = true,
    this.motion = const RaiseMotionRule(),
    this.motionEvery = const Duration(milliseconds: 30),
    this.nearUnder = 5,
    this.needsTwoDistances = true,
    this.nearOnlyOnceRaised = false,
    this.listeningNeedsRaise = true,
    this.listensAnywhere = false,
    this.recordsAfterListening = Duration.zero,
    this.startsAgainAfter = const Duration(milliseconds: 500),
    this.turnsScreenOff = true,
  });

  /// The preset of [platform]; [off] where a device has no earpiece.
  static RaisePolicy of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop || SoundPlatform.web => off,
  };

  /// Android's: the phone has to be raised as well as near, also while
  /// something plays, and only over a surface that asked for it.
  static const RaisePolicy android = RaisePolicy();

  /// iOS's: the distance alone moves what plays, wherever its user is; at rest
  /// it is read only for a second after a raise.
  static const RaisePolicy ios = RaisePolicy(
    motion: RaiseMotionRule(
      lasts: Duration.zero,
      holdsFor: Duration(seconds: 1),
    ),
    needsTwoDistances: false,
    nearOnlyOnceRaised: true,
    listeningNeedsRaise: false,
    listensAnywhere: true,
    recordsAfterListening: Duration(seconds: 1),
    turnsScreenOff: false,
  );

  /// No ear.
  static const RaisePolicy off = RaisePolicy(isOn: false);

  /// Whether anything is read at all.
  final bool isOn;

  /// When the phone is raised.
  final RaiseMotionRule motion;

  /// How often the motion is read.
  final Duration motionEvery;

  /// A distance under this, and under the most the sensor can tell, is near.
  final double nearUnder;

  /// Whether the distance is believed only once it changed: some sensors are
  /// stuck at one value.
  final bool needsTwoDistances;

  /// Whether, with nothing playing, the distance is read only while the phone
  /// counts as raised, rather than all along.
  final bool nearOnlyOnceRaised;

  /// Whether what plays moves to the ear only when the phone was raised; a
  /// device that cannot tell that goes by the distance alone.
  final bool listeningNeedsRaise;

  /// Whether what plays follows the ear also without a surface in front.
  final bool listensAnywhere;

  /// How long after listening ended at the ear a recording may start there.
  final Duration recordsAfterListening;

  /// What sounded at the ear for less than this does not start the next thing
  /// by ending there, so one that fails at once is not started for ever.
  final Duration startsAgainAfter;

  /// Whether the screen goes dark at the ear.
  final bool turnsScreenOff;

  /// A copy with the given values replaced.
  RaisePolicy copyWith({
    bool? isOn,
    RaiseMotionRule? motion,
    Duration? motionEvery,
    double? nearUnder,
    bool? needsTwoDistances,
    bool? nearOnlyOnceRaised,
    bool? listeningNeedsRaise,
    bool? listensAnywhere,
    Duration? recordsAfterListening,
    Duration? startsAgainAfter,
    bool? turnsScreenOff,
  }) => RaisePolicy(
    isOn: isOn ?? this.isOn,
    motion: motion ?? this.motion,
    motionEvery: motionEvery ?? this.motionEvery,
    nearUnder: nearUnder ?? this.nearUnder,
    needsTwoDistances: needsTwoDistances ?? this.needsTwoDistances,
    nearOnlyOnceRaised: nearOnlyOnceRaised ?? this.nearOnlyOnceRaised,
    listeningNeedsRaise: listeningNeedsRaise ?? this.listeningNeedsRaise,
    listensAnywhere: listensAnywhere ?? this.listensAnywhere,
    recordsAfterListening: recordsAfterListening ?? this.recordsAfterListening,
    startsAgainAfter: startsAgainAfter ?? this.startsAgainAfter,
    turnsScreenOff: turnsScreenOff ?? this.turnsScreenOff,
  );
}
