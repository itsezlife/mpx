import 'dart:math' as math;
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas.dart';
import 'package:mpx_editor/src/canvas/canvas_snap_track.dart';
import 'package:mpx_editor/src/paint/paint_shape_edit.dart';
import 'package:mpx_editor/src/paint/paint_shape_sight.dart';
import 'package:mpx_editor/src/paint/paint_state.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';

/// One gesture on a shape that places and angles may catch: where the fingers
/// ask the shape to be, and where it is.
///
/// The middle of the shape and its sides snap to those of the result, its turn
/// to multiples of an angle, all as seen. It keeps to one [CanvasView]: a
/// gesture ends when the picture moves.
final class PaintShapeSnap {
  PaintShapeSnap._(
    this._free, {
    required this.rules,
    required this.view,
    required this.turnsAll,
    required Duration time,
    required double degrees,
    required Offset center,
    required CanvasSnapTrack<_Side>? x,
    required CanvasSnapTrack<_Side>? y,
    required CanvasSnapTrack<int>? angle,
  }) : _time = time,
       _degrees = degrees,
       _center = center,
       _x = x,
       _y = y,
       _angle = angle;

  /// The start of a gesture on [shape] at [time], held at [handle], whole or
  /// by two fingers; null when nothing can catch it: an arrow, a corner, or
  /// no [rules].
  static PaintShapeSnap? start(
    PaintShape shape, {
    required CanvasSnapping? rules,
    required CanvasView? view,
    PaintHandle? handle,
    bool isPinch = false,
    Duration time = Duration.zero,
  }) {
    final box = PaintShapeEdit.boxOf(shape);
    if (rules == null || view == null || box == null) return null;
    if (isPinch && !rules.whilePinching) return null;
    final turns =
        isPinch || handle == PaintHandle.turn || handle == PaintHandle.point;
    final moves = handle == null;
    if (!turns && !moves) return null;

    final width = view.result.width;
    final reach = math.max(rules.reach, rules.reachShare * width);
    CanvasSnapTrack<_Side> side(double value, Map<_Side, double> places) =>
        CanvasSnapTrack(
          value,
          places,
          reach: reach,
          release: reach * rules.releaseFactor,
          maxSpeed: rules.maxSpeedShare * width,
          dwell: rules.dwell,
          ease: rules.ease,
          rest: rules.rest,
          startsHeld: rules.startsHeld,
        );
    final bounds = PaintShapeSight.boundsOf(shape, view);
    final degrees = _seen(box, view);
    return PaintShapeSnap._(
      shape,
      rules: rules,
      view: view,
      turnsAll: isPinch,
      time: time,
      degrees: degrees,
      center: bounds.center,
      x: moves ? side(bounds.center.dx, _across(rules, bounds, view)) : null,
      y: moves ? side(bounds.center.dy, _down(rules, bounds, view)) : null,
      angle: turns
          ? CanvasSnapTrack(
              degrees,
              _angles(rules, degrees),
              reach: rules.angleReach,
              release: rules.angleRelease,
              maxSpeed: rules.maxTurnSpeed,
              dwell: rules.dwell,
              ease: rules.ease,
              rest: rules.rest,
              startsHeld: rules.startsHeld,
            )
          : null,
    );
  }

  /// How it snaps.
  final CanvasSnapping rules;

  /// Where it is seen.
  final CanvasView view;

  /// Whether a bubble's tail turns with its body.
  final bool turnsAll;

  final CanvasSnapTrack<_Side>? _x;
  final CanvasSnapTrack<_Side>? _y;
  final CanvasSnapTrack<int>? _angle;

  // The shape if nothing held it, its turn and its middle as seen, and when
  // it was asked for.
  PaintShape _free;
  double _degrees;
  Offset _center;
  Duration _time;

  /// The fingers ask for [free] at [time]; returns whether something caught it
  /// now.
  bool moveTo(PaintShape free, Duration time) {
    final seconds = (time - _time).inMicroseconds / 1e6;
    double speed(double from, double to) =>
        seconds > 0 ? (to - from) / seconds : 0;

    // Past half a turn the angle goes on, and does not jump back.
    final seen = _seen(PaintShapeEdit.boxOf(free)!, view);
    final degrees = _degrees + (seen - _degrees + 180) % 360 - 180;
    var isCaught = false;
    if (_angle case final angle?) {
      isCaught = angle.moveTo(
        degrees,
        _angles(rules, degrees, angle.held),
        speed: speed(_degrees, degrees),
      );
    }
    final bounds = PaintShapeSight.boundsOf(free, view);
    final center = bounds.center;
    if ((_x, _y) case (final x?, final y?)) {
      final byX = x.moveTo(
        center.dx,
        _across(rules, bounds, view),
        speed: speed(_center.dx, center.dx),
      );
      final byY = y.moveTo(
        center.dy,
        _down(rules, bounds, view),
        speed: speed(_center.dy, center.dy),
      );
      isCaught = isCaught || byX || byY;
    }
    _free = free;
    _time = time;
    _degrees = degrees;
    _center = center;
    return isCaught;
  }

  /// Lets [elapsed] pass; returns whether something caught it.
  bool advance(Duration elapsed) {
    final byX = _x?.advance(elapsed) ?? false;
    final byY = _y?.advance(elapsed) ?? false;
    final byAngle = _angle?.advance(elapsed) ?? false;
    return byX || byY || byAngle;
  }

  /// The shape where it is now.
  PaintShape get shape => _at(_x?.value, _y?.value, _angle?.value ?? _degrees);

  /// The shape where it comes to rest.
  PaintShape get end => _at(_x?.end, _y?.end, _angle?.end ?? _degrees);

  PaintShape _at(double? x, double? y, double degrees) {
    var shape = _free;
    if (degrees != _degrees) {
      final by = (degrees - _degrees) * math.pi / 180;
      shape = PaintShapeEdit.turn(
        shape,
        PaintShapeSight.isMirrored(view) ? -by : by,
        withTail: turnsAll,
      );
    }
    if (x == null || y == null) return shape;
    final by = Offset(x, y) - _center;
    return by == Offset.zero
        ? shape
        : PaintShapeEdit.move(
            shape,
            view.toSource(by) - view.toSource(Offset.zero),
          );
  }

  /// The lines through what is held, across the result.
  List<PaintGuideLine> get guides {
    final (x, y) = (_x?.held, _y?.held);
    if (x == null && y == null) return const [];
    final result = view.result;
    final bounds = PaintShapeSight.boundsOf(shape, view);
    final at = Offset(
      switch (x) {
        _Side.start => bounds.left,
        _Side.end => bounds.right,
        _ => bounds.center.dx,
      },
      switch (y) {
        _Side.start => bounds.top,
        _Side.end => bounds.bottom,
        _ => bounds.center.dy,
      },
    );
    return [
      if (x != null)
        PaintGuideLine(Offset(at.dx, result.top), Offset(at.dx, result.bottom)),
      if (y != null)
        PaintGuideLine(Offset(result.left, at.dy), Offset(result.right, at.dy)),
    ];
  }

  // The turn as seen, clockwise.
  static double _seen(ShapeBox box, CanvasView view) {
    final turn = box.angle.degrees - PaintShapeSight.upright(view).degrees;
    return PaintShapeSight.isMirrored(view) ? -turn : turn;
  }

  // Where the middle of the shape may be caught, left to right.
  static Map<_Side, double> _across(
    CanvasSnapping rules,
    Rect bounds,
    CanvasView view,
  ) {
    final half = bounds.width / 2;
    return {
      _Side.middle: view.result.center.dx,
      if (rules.edges case final edges?) ...{
        _Side.start: view.result.left + edges.width + half,
        _Side.end: view.result.right - edges.width - half,
      },
    };
  }

  static Map<_Side, double> _down(
    CanvasSnapping rules,
    Rect bounds,
    CanvasView view,
  ) {
    final half = bounds.height / 2;
    return {
      _Side.middle: view.result.center.dy,
      if (rules.edges case final edges?) ...{
        _Side.start: view.result.top + edges.height + half,
        _Side.end: view.result.bottom - edges.height - half,
      },
    };
  }

  // The angles around [degrees] that catch, by their number, and [held].
  static Map<int, double> _angles(
    CanvasSnapping rules,
    double degrees, [
    int? held,
  ]) {
    final step = rules.angleStep;
    final below = (degrees / step).floor();
    return {
      for (final number in {below, below + 1, ?held}) number: number * step,
    };
  }
}

/// A side of the result, or its middle, that catches the shape's own.
enum _Side { start, middle, end }
