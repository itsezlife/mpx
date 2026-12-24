import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// How long one movement of the crop takes and how it gets there.
@immutable
sealed class CropTiming {
  const CropTiming();

  /// [curve] over [duration].
  const factory CropTiming.curve(Duration duration, {Curve curve}) =
      CropTiming$Curve;

  /// A spring of [stiffness] and [damping] on a unit mass, until it rests.
  const factory CropTiming.spring({
    required double stiffness,
    required double damping,
  }) = CropTiming$Spring;

  /// No movement: the end at once.
  static const CropTiming instant = CropTiming.curve(Duration.zero);

  /// The share of the way done after [elapsed], 1 at the end; a spring may
  /// pass 1 before it rests.
  double progressAt(Duration elapsed);

  /// Whether the movement is over after [elapsed].
  bool isDoneAt(Duration elapsed);
}

/// See [CropTiming.curve].
final class CropTiming$Curve extends CropTiming {
  /// Creates the timing.
  const CropTiming$Curve(this.duration, {this.curve = Curves.easeInOutSine});

  /// How long it takes.
  final Duration duration;

  /// How it gets there.
  final Curve curve;

  @override
  double progressAt(Duration elapsed) => isDoneAt(elapsed)
      ? 1
      : curve.transform(elapsed.inMicroseconds / duration.inMicroseconds);

  @override
  bool isDoneAt(Duration elapsed) => elapsed >= duration;

  @override
  bool operator ==(Object other) =>
      other is CropTiming$Curve &&
      other.duration == duration &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(duration, curve);
}

/// See [CropTiming.spring].
final class CropTiming$Spring extends CropTiming {
  /// Creates the timing.
  const CropTiming$Spring({required this.stiffness, required this.damping});

  /// The pull towards the end.
  final double stiffness;

  /// What slows it.
  final double damping;

  SpringSimulation get _simulation => SpringSimulation(
    SpringDescription(mass: 1, stiffness: stiffness, damping: damping),
    0,
    1,
    0,
  );

  @override
  double progressAt(Duration elapsed) {
    final simulation = _simulation;
    final seconds = _seconds(elapsed);
    return simulation.isDone(seconds) ? 1 : simulation.x(seconds);
  }

  @override
  bool isDoneAt(Duration elapsed) => _simulation.isDone(_seconds(elapsed));

  static double _seconds(Duration elapsed) =>
      elapsed.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  bool operator ==(Object other) =>
      other is CropTiming$Spring &&
      other.stiffness == stiffness &&
      other.damping == damping;

  @override
  int get hashCode => Object.hash(stiffness, damping);
}

/// The crop's movements. Input is ignored while any of them but the grid's
/// runs, so they are also the guard against a burst of taps.
@immutable
final class CropMotion {
  /// Creates the motion; the defaults are [$Android]'s.
  const CropMotion({
    this.fitBack = const CropTiming.curve(Duration(milliseconds: 200)),
    this.fill = const CropTiming.curve(Duration(milliseconds: 300)),
    this.fillDelay = Duration.zero,
    this.whole = const CropTiming.curve(Duration(milliseconds: 250)),
    this.turn = const CropTiming.curve(Duration(milliseconds: 250)),
    this.mirror = const CropTiming.curve(Duration(milliseconds: 250)),
    this.ratio = const CropTiming.curve(Duration(milliseconds: 300)),
    this.reset = CropTiming.instant,
    this.gridComes = const Duration(milliseconds: 200),
    this.gridLinger = const Duration(milliseconds: 200),
    this.gridFade = const Duration(milliseconds: 200),
  });

  /// Android's motion.
  static const CropMotion $Android = CropMotion();

  /// iOS's motion.
  static const CropMotion $IOS = CropMotion(
    fitBack: _spring,
    fill: _spring,
    fillDelay: Duration(seconds: 1),
    whole: _spring,
    turn: _spring,
    mirror: CropTiming.instant,
    ratio: _spring,
    reset: _spring,
    gridLinger: Duration(seconds: 1),
  );

  /// The motion of macOS, Windows and Linux: only the grid's: it is
  /// there at once, and goes slower.
  static const CropMotion $Desktop = CropMotion(
    fitBack: CropTiming.instant,
    fill: CropTiming.instant,
    whole: CropTiming.instant,
    turn: CropTiming.instant,
    mirror: CropTiming.instant,
    ratio: CropTiming.instant,
    gridComes: Duration.zero,
    gridLinger: Duration.zero,
    gridFade: Duration(milliseconds: 100),
  );

  /// A browser's motion.
  static const CropMotion $Web = CropMotion(
    fitBack: CropTiming.curve(
      Duration(milliseconds: 120),
      curve: Curves.easeInOut,
    ),
    fill: _web,
    whole: _web,
    turn: _web,
    mirror: _web,
    ratio: _web,
    reset: _web,
    gridLinger: Duration.zero,
  );

  /// No movement, for a user who asked the system for less.
  static const CropMotion none = CropMotion(
    fitBack: CropTiming.instant,
    fill: CropTiming.instant,
    whole: CropTiming.instant,
    turn: CropTiming.instant,
    mirror: CropTiming.instant,
    ratio: CropTiming.instant,
    gridComes: Duration.zero,
    gridLinger: Duration.zero,
    gridFade: Duration.zero,
  );

  static const CropTiming _web = CropTiming.curve(
    Duration(milliseconds: 200),
    curve: Curves.easeInOut,
  );

  // Quick, with next to no bounce: a damping ratio of 0.94.
  static const CropTiming _spring = CropTiming.spring(
    stiffness: 236,
    damping: 28.9,
  );

  /// The preset for [environment].
  static CropMotion forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => $Web,
      };

  /// The picture back over the frame after a pan or a zoom.
  final CropTiming fitBack;

  /// The frame back to its place after a handle was let go.
  final CropTiming fill;

  /// How long the frame waits before [fill]. The wait takes input; a new
  /// gesture starts it over.
  final Duration fillDelay;

  /// The way back to the whole picture before a turn.
  final CropTiming whole;

  /// A quarter turn.
  final CropTiming turn;

  /// A flip.
  final CropTiming mirror;

  /// The way to a picked ratio.
  final CropTiming ratio;

  /// The way of a reset or of the suggested angle.
  final CropTiming reset;

  /// How long the grid takes to come.
  final Duration gridComes;

  /// How long the grid stays after a gesture.
  final Duration gridLinger;

  /// How long the grid takes to go.
  final Duration gridFade;

  /// This motion with the given fields replaced.
  CropMotion copyWith({
    CropTiming? fitBack,
    CropTiming? fill,
    Duration? fillDelay,
    CropTiming? whole,
    CropTiming? turn,
    CropTiming? mirror,
    CropTiming? ratio,
    CropTiming? reset,
    Duration? gridComes,
    Duration? gridLinger,
    Duration? gridFade,
  }) => CropMotion(
    fitBack: fitBack ?? this.fitBack,
    fill: fill ?? this.fill,
    fillDelay: fillDelay ?? this.fillDelay,
    whole: whole ?? this.whole,
    turn: turn ?? this.turn,
    mirror: mirror ?? this.mirror,
    ratio: ratio ?? this.ratio,
    reset: reset ?? this.reset,
    gridComes: gridComes ?? this.gridComes,
    gridLinger: gridLinger ?? this.gridLinger,
    gridFade: gridFade ?? this.gridFade,
  );

  @override
  bool operator ==(Object other) =>
      other is CropMotion &&
      other.fitBack == fitBack &&
      other.fill == fill &&
      other.fillDelay == fillDelay &&
      other.whole == whole &&
      other.turn == turn &&
      other.mirror == mirror &&
      other.ratio == ratio &&
      other.reset == reset &&
      other.gridComes == gridComes &&
      other.gridLinger == gridLinger &&
      other.gridFade == gridFade;

  @override
  int get hashCode => Object.hash(
    fitBack,
    fill,
    fillDelay,
    whole,
    turn,
    mirror,
    ratio,
    reset,
    gridComes,
    gridLinger,
    gridFade,
  );
}
