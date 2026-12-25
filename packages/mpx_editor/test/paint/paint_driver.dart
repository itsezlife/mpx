import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// Plays the canvas and the fingers of a paint: a 4000 x 2000 picture shown
/// 400 wide, a tenth of its size.
final class PaintDriver {
  PaintDriver([
    PaintPolicy policy = PaintPolicy.$Android,
    PaintPart? initial,
    EditorMemory? memory,
  ]) : paint = PaintController(
         source: picture,
         policy: policy,
         paint: initial,
         memory: memory,
       ) {
    paint
      ..viewChanged(view())
      ..addEventListener(events.add);
  }

  static const picture = MediaDimensions(4000, 2000);

  final PaintController paint;
  final List<PaintEvent> events = [];
  Duration _time = Duration.zero;

  /// The canvas at [zoom], the result turned by [degrees] and [mirrored]
  /// about its middle.
  static CanvasView view({
    double zoom = 1,
    double degrees = 0,
    bool mirrored = false,
  }) {
    final scale = 0.1 * zoom;
    final angle = degrees * math.pi / 180;
    final (cos, sin) = (math.cos(angle) * scale, math.sin(angle) * scale);
    final (xx, xy) = (mirrored ? -cos : cos, mirrored ? -sin : sin);
    // The picture's middle is the canvas's.
    return CanvasView(
      size: const Size(400, 400),
      area: const Rect.fromLTWH(0, 0, 400, 400),
      result: Rect.fromCenter(
        center: const Offset(200, 200),
        width: 400 * zoom,
        height: 200 * zoom,
      ),
      matrix: Float64List(16)
        ..[0] = xx
        ..[1] = xy
        ..[4] = -sin
        ..[5] = cos
        ..[10] = 1
        ..[12] = 200 - (xx * 2000 - sin * 1000)
        ..[13] = 200 - (xy * 2000 + cos * 1000)
        ..[15] = 1,
      zoom: zoom,
    );
  }

  /// A canvas that shows all of a picture of [size], [scale] times as large.
  static CanvasView viewOf(MediaDimensions size, {required double scale}) {
    final result = Offset.zero & Size(size.width * scale, size.height * scale);
    return CanvasView(
      size: result.size,
      area: result,
      result: result,
      matrix: Float64List(16)
        ..[0] = scale
        ..[5] = scale
        ..[10] = 1
        ..[15] = 1,
    );
  }

  List<PaintItem> get items => paint.value.paint?.items ?? const [];
  PaintItem$Stroke get stroke => items.last as PaintItem$Stroke;
  int get steps => events.whereType<PaintEvent$Step>().length;

  CanvasPointer _pointer(
    int id,
    Offset at, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
    double? pressure,
    bool shift = false,
    bool stretch = false,
    bool secondary = false,
  }) => CanvasPointer(
    id,
    at,
    kind: kind,
    pressure: pressure,
    isConstrained: shift,
    isStretching: stretch,
    isSecondary: secondary,
    time: _time += const Duration(milliseconds: 8),
  );

  bool down(
    Offset at, {
    int id = 1,
    PointerDeviceKind kind = PointerDeviceKind.touch,
    double? pressure,
    bool secondary = false,
  }) => paint.pointerDown(
    _pointer(id, at, kind: kind, pressure: pressure, secondary: secondary),
  );

  void move(
    Offset at, {
    int id = 1,
    PointerDeviceKind kind = PointerDeviceKind.touch,
    double? pressure,
    bool shift = false,
    bool stretch = false,
    bool secondary = false,
  }) => paint.pointerMove(
    _pointer(
      id,
      at,
      kind: kind,
      pressure: pressure,
      shift: shift,
      stretch: stretch,
      secondary: secondary,
    ),
  );

  void up([Offset at = Offset.zero, int id = 1]) =>
      paint.pointerUp(_pointer(id, at));

  /// Lets [milliseconds] pass as the canvas does: frame by frame, and only
  /// while something waits for them.
  void wait(int milliseconds) {
    for (var passed = 0; passed < milliseconds; passed += 10) {
      _time += const Duration(milliseconds: 10);
      if (paint.needsFrames.value) {
        paint.advance(const Duration(milliseconds: 10));
      }
    }
  }

  /// What was felt so far.
  List<PaintHaptic> get felt => [
    for (final event in events)
      if (event case PaintEvent$Haptic(:final haptic)) haptic,
  ];

  /// A finger along [points] in steps of 4 pixels, left down.
  void follow(List<Offset> points) {
    down(points.first);
    for (var i = 1; i < points.length; i++) {
      final way = points[i] - points[i - 1];
      final steps = math.max(1, way.distance ~/ 4);
      for (var step = 1; step <= steps; step++) {
        move(points[i - 1] + way * (step / steps));
      }
    }
  }

  /// One finger from [from] to [to], left down.
  void drag(Offset from, Offset to) {
    down(from);
    for (var i = 1; i <= 10; i++) {
      move(Offset.lerp(from, to, i / 10)!);
    }
  }

  /// A whole stroke.
  void draw(Offset from, Offset to) {
    drag(from, to);
    up(to);
  }

  void tap(Offset at) {
    down(at);
    up(at);
  }

  /// A line's width on the screen, in logical pixels.
  double onScreen(double width, {double zoom = 1}) => width * 0.1 * zoom;
}

/// Lines a hand may draw on the driver's canvas.
abstract final class PaintDrawings {
  /// A circle of 100 pixels about the canvas's middle.
  static final List<Offset> circle = [
    for (var i = 0; i <= 48; i++)
      const Offset(200, 200) + Offset.fromDirection(i / 24 * math.pi, 50),
  ];

  /// An arrow to the right, 120 pixels long.
  static const List<Offset> arrow = [
    Offset(140, 200),
    Offset(260, 200),
    Offset(235, 182),
    Offset(260, 200),
    Offset(235, 218),
  ];

  /// A line that is no shape.
  static const List<Offset> line = [Offset(100, 200), Offset(260, 210)];
}
