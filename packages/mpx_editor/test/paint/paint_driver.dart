import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// Plays the canvas and the fingers of a paint: a 4000 x 2000 picture shown
/// 400 wide, a tenth of its size.
final class PaintDriver {
  PaintDriver([PaintPolicy policy = PaintPolicy.$Android, PaintPart? initial])
    : paint = PaintController(source: picture, policy: policy, paint: initial) {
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

  List<PaintItem> get items => paint.value.paint?.items ?? const [];
  PaintItem$Stroke get stroke => items.last as PaintItem$Stroke;
  int get steps => events.whereType<PaintEvent$Step>().length;

  CanvasPointer _pointer(
    int id,
    Offset at, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
    double? pressure,
  }) => CanvasPointer(
    id,
    at,
    kind: kind,
    pressure: pressure,
    time: _time += const Duration(milliseconds: 8),
  );

  bool down(
    Offset at, {
    int id = 1,
    PointerDeviceKind kind = PointerDeviceKind.touch,
    double? pressure,
  }) => paint.pointerDown(_pointer(id, at, kind: kind, pressure: pressure));

  void move(
    Offset at, {
    int id = 1,
    PointerDeviceKind kind = PointerDeviceKind.touch,
    double? pressure,
  }) => paint.pointerMove(_pointer(id, at, kind: kind, pressure: pressure));

  void up([Offset at = Offset.zero, int id = 1]) =>
      paint.pointerUp(_pointer(id, at));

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
