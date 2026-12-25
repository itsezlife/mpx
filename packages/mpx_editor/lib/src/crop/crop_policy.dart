import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/crop/crop_frame.dart';
import 'package:mpx_editor/src/crop/crop_ratio.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// What a drag moves.
enum CropManner {
  /// The picture pans and zooms under a frame that keeps its place.
  pictureUnderFrame,

  /// The picture stands; the frame moves and resizes over it. No zoom.
  frameOverPicture,
}

/// What happens to a drag or a pinch past the picture's edge. Whatever it
/// allows, letting go brings the picture back over the whole frame.
enum CropOverpull {
  /// Stops at the edge.
  none,

  /// Goes on, a quarter as far; zoom stops at its limits.
  quarter,

  /// Goes on, less the further it is, for zoom too.
  rubberBand,

  /// Goes on freely; only the largest zoom holds.
  free,
}

/// What a quarter turn starts from.
enum CropTurn {
  /// The whole picture: pan, zoom, wheel and the user's ratio are dropped,
  /// and only then it turns.
  whole,

  /// The crop as it is.
  asIs,

  /// The largest crop of the locked ratio, straightened to the nearest right
  /// angle.
  straight,
}

/// How the crop takes a ratio the user picks.
enum CropRatioFit {
  /// The largest that fits inside the crop.
  inside,

  /// The crop's width, with the height that follows.
  sameWidth,

  /// The largest the picture has, about the crop's centre.
  largest,

  /// The largest the picture has, about the picture's centre and
  /// straightened to the nearest right angle.
  whole,
}

/// What the reset control offers.
enum CropReset {
  /// Nothing: it does not show.
  none,

  /// Back to the untouched picture.
  reset,

  /// The suggested angle, on an untouched picture.
  auto,
}

/// The lines drawn over the picture inside the frame.
enum CropGrid {
  /// None.
  none(0),

  /// Three cells a side.
  thirds(3),

  /// Nine cells a side, to judge an angle by.
  fine(9);

  const CropGrid(this.cells);

  /// The cells along each side; one line fewer lies between them.
  final int cells;
}

/// How the angle wheel behaves.
@immutable
final class CropWheel {
  /// Creates the rules.
  const CropWheel({
    this.range = 45,
    this.degreesPerPixel = 1 / 5,
    this.deadZone = 0,
    this.notch,
    this.hold,
  });

  /// The furthest turn either way, in degrees, up to 90. A wheel left at 90
  /// becomes a quarter turn.
  final double range;

  /// The turn for one logical pixel of drag.
  final double degreesPerPixel;

  /// An angle smaller than this reads as 0.
  final double deadZone;

  /// Degrees between two notches that may be felt; null for none.
  final double? notch;

  /// The pull to 0 when the wheel lingers near it; null for none.
  final CropWheelHold? hold;

  @override
  bool operator ==(Object other) =>
      other is CropWheel &&
      other.range == range &&
      other.degreesPerPixel == degreesPerPixel &&
      other.deadZone == deadZone &&
      other.notch == notch &&
      other.hold == hold;

  @override
  int get hashCode =>
      Object.hash(range, degreesPerPixel, deadZone, notch, hold);
}

/// A wheel that enters [zone] and stays there for [delay] eases to 0 over
/// [ease], rests there for [rest], and eases back under the finger.
@immutable
final class CropWheelHold {
  /// Creates the rules.
  const CropWheelHold({
    required this.zone,
    this.delay = const Duration(milliseconds: 200),
    this.ease = const Duration(milliseconds: 200),
    this.rest = const Duration(milliseconds: 750),
  });

  /// How near 0 it starts, in degrees.
  final double zone;

  /// How long the wheel lingers first.
  final Duration delay;

  /// How long the way to 0 and back takes.
  final Duration ease;

  /// How long it rests at 0.
  final Duration rest;

  @override
  bool operator ==(Object other) =>
      other is CropWheelHold &&
      other.zone == zone &&
      other.delay == delay &&
      other.ease == ease &&
      other.rest == rest;

  @override
  int get hashCode => Object.hash(zone, delay, ease, rest);
}

/// How the crop answers to the user. Every cell is a host's to change.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | [manner] | picture under frame | picture under frame | frame over picture | picture under frame |
/// | [overpull] | free | rubber band | none | a quarter |
/// | [maxZoom] | 30 | 10 | none | 20 |
/// | [scrollZooms] | no | no | under a fixed frame | yes |
/// | [minFrameSide] / video | 32 / 64 | 44 | 20 | by zoom |
/// | [edgesWhenLocked] | yes | yes | no | yes |
/// | wheel | ±45°, notches | ±45°, photo only | none | ±90°, hold near 0 |
/// | [turn] | back, from the whole | back, as it is | on, as it is | back, straightened |
/// | [reset] | yes | yes, and auto | no | no |
/// | [gridOnPress] | no | no | yes | no |
/// | [cornerRadii] | none | none | four | none |
///
/// A frame the scenario fixed ([CropFrame.isLocked]) takes [fixedManner] and
/// [fixedMaxZoom], and has no grid but by [gridOnPress], no wheel, and handles
/// only when the frame is what moves.
@immutable
final class CropPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const CropPolicy({
    this.manner = CropManner.pictureUnderFrame,
    this.fixedManner = CropManner.pictureUnderFrame,
    this.panSlop = 1,
    this.overpull = CropOverpull.free,
    this.maxZoom = 30,
    this.fixedMaxZoom = 30,
    this.scrollZooms = false,
    this.handleExtent = 32,
    this.minFrameSide = 32,
    this.minVideoFrameSide = 64,
    this.edgesWhenLocked = true,
    this.wheel = const CropWheel(
      degreesPerPixel: 1 / (math.pi * 1.65),
      deadZone: 0.05,
      notch: 2.5,
    ),
    this.wheelOn = const {
      EditSourceKind.photo,
      EditSourceKind.video,
      EditSourceKind.animation,
      EditSourceKind.cover,
    },
    this.turn = CropTurn.whole,
    this.turnsClockwise = false,
    this.ratios = _mobileRatios,
    this.ratiosFollowFrame = true,
    this.pressUnlocksRatio = false,
    this.ratioFit = CropRatioFit.inside,
    this.gridAtRest = CropGrid.none,
    this.gridWhileMoving = CropGrid.thirds,
    this.gridWhileResizing = CropGrid.thirds,
    this.gridWhileTurning = CropGrid.fine,
    this.gridOnPress = false,
    this.reset = true,
    this.auto = false,
    this.cornerRadii = const [],
  });

  /// Android's behaviour.
  static const CropPolicy $Android = CropPolicy();

  /// iOS's behaviour.
  static const CropPolicy $IOS = CropPolicy(
    panSlop: 10,
    overpull: CropOverpull.rubberBand,
    maxZoom: 10,
    fixedMaxZoom: 4,
    handleExtent: 44,
    minFrameSide: 44,
    minVideoFrameSide: 44,
    wheel: CropWheel(degreesPerPixel: 1 / (math.pi * 1.15)),
    wheelOn: {EditSourceKind.photo},
    turn: CropTurn.asIs,
    pressUnlocksRatio: true,
    ratioFit: CropRatioFit.sameWidth,
    auto: true,
  );

  /// The behaviour of macOS, Windows and Linux.
  static const CropPolicy $Desktop = CropPolicy(
    manner: CropManner.frameOverPicture,
    panSlop: 0,
    overpull: CropOverpull.none,
    maxZoom: double.infinity,
    fixedMaxZoom: 10,
    scrollZooms: true,
    handleExtent: 10,
    minFrameSide: 20,
    minVideoFrameSide: 20,
    edgesWhenLocked: false,
    wheel: CropWheel(),
    wheelOn: {},
    turn: CropTurn.asIs,
    turnsClockwise: true,
    ratios: [
      CropRatio.original(),
      CropRatio.of(1, 1),
      CropRatio.of(3, 2),
      CropRatio.of(16, 9),
      CropRatio.of(3, 4),
      CropRatio.of(9, 16),
      CropRatio.free(),
    ],
    ratiosFollowFrame: false,
    ratioFit: CropRatioFit.largest,
    gridWhileTurning: CropGrid.none,
    gridOnPress: true,
    reset: false,
    cornerRadii: [0.3, 0.2, 0.12, 0],
  );

  /// A browser's behaviour, on a phone or a computer; [forEnvironment] gives
  /// a finger larger handles.
  static const CropPolicy $Web = CropPolicy(
    panSlop: 0,
    overpull: CropOverpull.quarter,
    maxZoom: 20,
    fixedMaxZoom: 20,
    scrollZooms: true,
    handleExtent: 10,
    minFrameSide: 0,
    minVideoFrameSide: 0,
    wheel: CropWheel(
      range: 90,
      degreesPerPixel: 15 / 42,
      hold: CropWheelHold(zone: 40 * 15 / 42),
    ),
    turn: CropTurn.straight,
    ratios: [
      CropRatio.free(),
      CropRatio.original(),
      CropRatio.of(1, 1),
      CropRatio.of(3, 2),
      CropRatio.of(2, 3),
      CropRatio.of(4, 3),
      CropRatio.of(3, 4),
      CropRatio.of(5, 4),
      CropRatio.of(4, 5),
      CropRatio.of(7, 5),
      CropRatio.of(5, 7),
      CropRatio.of(16, 9),
      CropRatio.of(9, 16),
    ],
    ratiosFollowFrame: false,
    ratioFit: CropRatioFit.whole,
    gridAtRest: CropGrid.thirds,
    gridWhileTurning: CropGrid.thirds,
    reset: false,
  );

  static const List<CropRatio> _mobileRatios = [
    CropRatio.original(),
    CropRatio.of(1, 1),
    CropRatio.of(3, 2),
    CropRatio.of(5, 3),
    CropRatio.of(4, 3),
    CropRatio.of(5, 4),
    CropRatio.of(7, 5),
    CropRatio.of(16, 9),
  ];

  /// The preset for [environment].
  static CropPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => switch (environment.input) {
          EditInputClass.pointer => $Web,
          EditInputClass.touch => $Web.copyWith(handleExtent: 24),
        },
      };

  /// What a drag moves.
  final CropManner manner;

  /// What a drag moves when the scenario fixed the frame.
  final CropManner fixedManner;

  /// How far a finger goes before it pans, in logical pixels.
  final double panSlop;

  /// What happens past the picture's edge.
  final CropOverpull overpull;

  /// The largest zoom: how many times the crop goes into the largest one of
  /// its ratio. It is also what bounds how small a crop can get.
  final double maxZoom;

  /// [maxZoom] under a frame the scenario fixed.
  final double fixedMaxZoom;

  /// Whether a scroll zooms the picture under the frame.
  final bool scrollZooms;

  /// The side of the box that takes a handle, centred on it, in logical
  /// pixels.
  final double handleExtent;

  /// The smallest side a handle leaves the frame, in logical pixels.
  final double minFrameSide;

  /// [minFrameSide] for anything but a photo.
  final double minVideoFrameSide;

  /// Whether the edges have handles while the user's ratio is locked; the
  /// corners always do.
  final bool edgesWhenLocked;

  /// How the angle wheel behaves where there is one.
  final CropWheel wheel;

  /// The kinds of source with a wheel by default.
  final Set<EditSourceKind> wheelOn;

  /// What a quarter turn starts from.
  final CropTurn turn;

  /// Whether a quarter turn goes clockwise.
  final bool turnsClockwise;

  /// The ratio list.
  final List<CropRatio> ratios;

  /// Whether the list lies or stands as the frame does.
  final bool ratiosFollowFrame;

  /// Whether pressing the ratio control while locked unlocks instead of
  /// opening the list.
  final bool pressUnlocksRatio;

  /// How the crop takes a picked ratio.
  final CropRatioFit ratioFit;

  /// The grid while nothing happens.
  final CropGrid gridAtRest;

  /// The grid during a pan or a zoom.
  final CropGrid gridWhileMoving;

  /// The grid while a handle is held.
  final CropGrid gridWhileResizing;

  /// The grid while the wheel turns.
  final CropGrid gridWhileTurning;

  /// Whether the grid is there from the press on, before anything moves, and
  /// over a frame the scenario fixed too.
  final bool gridOnPress;

  /// Whether a reset is offered while something is changed.
  final bool reset;

  /// Whether the suggested angle is offered on an untouched picture.
  final bool auto;

  /// The corners the user may choose for a frame the scenario gave round ones,
  /// as fractions of its shorter side; the first is what it opens with. Empty
  /// for the scenario's own and no choice.
  final List<double> cornerRadii;

  /// This policy with the given fields replaced.
  CropPolicy copyWith({
    CropManner? manner,
    CropManner? fixedManner,
    double? panSlop,
    CropOverpull? overpull,
    double? maxZoom,
    double? fixedMaxZoom,
    bool? scrollZooms,
    double? handleExtent,
    double? minFrameSide,
    double? minVideoFrameSide,
    bool? edgesWhenLocked,
    CropWheel? wheel,
    Set<EditSourceKind>? wheelOn,
    CropTurn? turn,
    bool? turnsClockwise,
    List<CropRatio>? ratios,
    bool? ratiosFollowFrame,
    bool? pressUnlocksRatio,
    CropRatioFit? ratioFit,
    CropGrid? gridAtRest,
    CropGrid? gridWhileMoving,
    CropGrid? gridWhileResizing,
    CropGrid? gridWhileTurning,
    bool? gridOnPress,
    bool? reset,
    bool? auto,
    List<double>? cornerRadii,
  }) => CropPolicy(
    manner: manner ?? this.manner,
    fixedManner: fixedManner ?? this.fixedManner,
    panSlop: panSlop ?? this.panSlop,
    overpull: overpull ?? this.overpull,
    maxZoom: maxZoom ?? this.maxZoom,
    fixedMaxZoom: fixedMaxZoom ?? this.fixedMaxZoom,
    scrollZooms: scrollZooms ?? this.scrollZooms,
    handleExtent: handleExtent ?? this.handleExtent,
    minFrameSide: minFrameSide ?? this.minFrameSide,
    minVideoFrameSide: minVideoFrameSide ?? this.minVideoFrameSide,
    edgesWhenLocked: edgesWhenLocked ?? this.edgesWhenLocked,
    wheel: wheel ?? this.wheel,
    wheelOn: wheelOn ?? this.wheelOn,
    turn: turn ?? this.turn,
    turnsClockwise: turnsClockwise ?? this.turnsClockwise,
    ratios: ratios ?? this.ratios,
    ratiosFollowFrame: ratiosFollowFrame ?? this.ratiosFollowFrame,
    pressUnlocksRatio: pressUnlocksRatio ?? this.pressUnlocksRatio,
    ratioFit: ratioFit ?? this.ratioFit,
    gridAtRest: gridAtRest ?? this.gridAtRest,
    gridWhileMoving: gridWhileMoving ?? this.gridWhileMoving,
    gridWhileResizing: gridWhileResizing ?? this.gridWhileResizing,
    gridWhileTurning: gridWhileTurning ?? this.gridWhileTurning,
    gridOnPress: gridOnPress ?? this.gridOnPress,
    reset: reset ?? this.reset,
    auto: auto ?? this.auto,
    cornerRadii: cornerRadii ?? this.cornerRadii,
  );

  @override
  bool operator ==(Object other) =>
      other is CropPolicy &&
      other.manner == manner &&
      other.fixedManner == fixedManner &&
      other.panSlop == panSlop &&
      other.overpull == overpull &&
      other.maxZoom == maxZoom &&
      other.fixedMaxZoom == fixedMaxZoom &&
      other.scrollZooms == scrollZooms &&
      other.handleExtent == handleExtent &&
      other.minFrameSide == minFrameSide &&
      other.minVideoFrameSide == minVideoFrameSide &&
      other.edgesWhenLocked == edgesWhenLocked &&
      other.wheel == wheel &&
      setEquals(other.wheelOn, wheelOn) &&
      other.turn == turn &&
      other.turnsClockwise == turnsClockwise &&
      listEquals(other.ratios, ratios) &&
      other.ratiosFollowFrame == ratiosFollowFrame &&
      other.pressUnlocksRatio == pressUnlocksRatio &&
      other.ratioFit == ratioFit &&
      other.gridAtRest == gridAtRest &&
      other.gridWhileMoving == gridWhileMoving &&
      other.gridWhileResizing == gridWhileResizing &&
      other.gridWhileTurning == gridWhileTurning &&
      other.gridOnPress == gridOnPress &&
      other.reset == reset &&
      other.auto == auto &&
      listEquals(other.cornerRadii, cornerRadii);

  @override
  int get hashCode => Object.hashAll([
    manner,
    fixedManner,
    panSlop,
    overpull,
    maxZoom,
    fixedMaxZoom,
    scrollZooms,
    handleExtent,
    minFrameSide,
    minVideoFrameSide,
    edgesWhenLocked,
    wheel,
    Object.hashAllUnordered(wheelOn),
    turn,
    turnsClockwise,
    Object.hashAll(ratios),
    ratiosFollowFrame,
    pressUnlocksRatio,
    ratioFit,
    gridAtRest,
    gridWhileMoving,
    gridWhileResizing,
    gridWhileTurning,
    gridOnPress,
    reset,
    auto,
    Object.hashAll(cornerRadii),
  ]);
}
