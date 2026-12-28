import 'dart:ui';

import 'package:flutter/foundation.dart';

/// How a thing under the finger, an entity or a shape, is drawn to the middle,
/// the edges and the right angles, and how it gets away.
///
/// A place catches the thing once the finger stays within its reach for
/// [dwell]; the thing then eases to it over [ease] and rests there until the
/// finger has gone further than the release. Lengths are in logical pixels,
/// a share is of the width the result is shown in, and the longer of the two
/// counts.
@immutable
final class CanvasSnapping {
  /// Creates the rules; the defaults are Android's.
  const CanvasSnapping({
    this.reach = 12,
    this.reachShare = 0,
    this.releaseFactor = 1,
    this.edges = const Size(8, 64),
    this.angleStep = 90,
    this.angleReach = 4,
    this.angleRelease = 12,
    this.dwell = const Duration(milliseconds: 250),
    this.ease = const Duration(milliseconds: 150),
    this.rest = Duration.zero,
    this.maxSpeedShare = double.infinity,
    this.maxTurnSpeed = double.infinity,
    this.whilePinching = false,
    this.startsHeld = true,
  });

  /// The rules of iOS: at once, but only for a slow finger; more angles, no
  /// edges, and a pause between two snaps.
  static const CanvasSnapping $IOS = CanvasSnapping(
    reach: 0,
    reachShare: 0.02,
    releaseFactor: 2,
    edges: null,
    angleStep: 45,
    angleReach: 0.573,
    angleRelease: 25.8,
    dwell: Duration.zero,
    ease: Duration.zero,
    rest: Duration(seconds: 1),
    maxSpeedShare: 0.24,
    maxTurnSpeed: 20,
    whilePinching: true,
    startsHeld: false,
  );

  /// The rules of iOS for a shape: the picture's sides catch its own too.
  static const CanvasSnapping $IOSShapes = CanvasSnapping(
    reach: 0,
    reachShare: 0.02,
    releaseFactor: 2,
    edges: Size.zero,
    angleStep: 45,
    angleReach: 0.573,
    angleRelease: 25.8,
    dwell: Duration.zero,
    ease: Duration.zero,
    rest: Duration(seconds: 1),
    maxSpeedShare: 0.24,
    maxTurnSpeed: 20,
    whilePinching: true,
    startsHeld: false,
  );

  /// How near a place catches.
  final double reach;

  /// [reach] as a share of the result's width.
  final double reachShare;

  /// How many reaches away a place lets go.
  final double releaseFactor;

  /// The distance of the snapping edges from the result's sides, and from its
  /// top and bottom; null when only the middle snaps.
  final Size? edges;

  /// Every multiple of this many degrees, as seen, catches.
  final double angleStep;

  /// How near an angle catches, in degrees.
  final double angleReach;

  /// How far away an angle lets go, in degrees.
  final double angleRelease;

  /// How long the finger stays within reach first.
  final Duration dwell;

  /// How long the way to the place, and back under the finger, takes.
  final Duration ease;

  /// How long after a snap the same axis does not snap again.
  final Duration rest;

  /// The fastest a finger may go to be caught, in result widths a second.
  final double maxSpeedShare;

  /// The fastest a thing may turn to be caught, in degrees a second.
  final double maxTurnSpeed;

  /// Whether two fingers snap too.
  final bool whilePinching;

  /// Whether a thing that stands on a place is held by it when a gesture
  /// begins; else it moves away freely.
  final bool startsHeld;

  @override
  bool operator ==(Object other) =>
      other is CanvasSnapping &&
      other.reach == reach &&
      other.reachShare == reachShare &&
      other.releaseFactor == releaseFactor &&
      other.edges == edges &&
      other.angleStep == angleStep &&
      other.angleReach == angleReach &&
      other.angleRelease == angleRelease &&
      other.dwell == dwell &&
      other.ease == ease &&
      other.rest == rest &&
      other.maxSpeedShare == maxSpeedShare &&
      other.maxTurnSpeed == maxTurnSpeed &&
      other.whilePinching == whilePinching &&
      other.startsHeld == startsHeld;

  @override
  int get hashCode => Object.hash(
    reach,
    reachShare,
    releaseFactor,
    edges,
    angleStep,
    angleReach,
    angleRelease,
    dwell,
    ease,
    rest,
    maxSpeedShare,
    maxTurnSpeed,
    whilePinching,
    startsHeld,
  );
}
