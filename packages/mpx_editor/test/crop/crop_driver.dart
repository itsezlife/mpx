import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// Plays the canvas and the fingers of a crop: a 400 x 400 area, a 4000 x
/// 3000 picture, and time that passes only when told.
final class CropDriver {
  CropDriver(
    CropPolicy policy, {
    CropMotion? motion,
    GeometryPart? geometry,
    CropFrame frame = const CropFrame.free(),
    EditSourceKind kind = EditSourceKind.photo,
    EditAngle? suggestedAngle,
    bool? hasWheel,
    MediaDimensions source = picture,
    bool isShown = true,
  }) : crop = CropController(
         source: source,
         geometry: geometry,
         frame: frame,
         kind: kind,
         policy: policy,
         motion: motion ?? CropMotion.$Android,
         suggestedAngle: suggestedAngle,
         hasWheel: hasWheel,
       ) {
    if (isShown) crop.layout(area);
    crop.addEventListener(events.add);
  }

  static const picture = MediaDimensions(4000, 3000);
  static const area = Rect.fromLTWH(0, 0, 400, 400);

  /// The middle half of [picture].
  static final half = GeometryPart(
    center: SourcePoint(2000, 1500),
    size: SourceSize(2000, 1500),
  );

  final CropController crop;
  final List<CropEvent> events = [];

  CropScene get scene => crop.scene.value!;
  CropPhase get phase => crop.value.phase;

  /// The crop as a part, the whole picture included.
  GeometryPart get part =>
      crop.value.geometry ?? GeometryPart.full(crop.source);

  int get steps => events.whereType<CropEvent$Step>().length;

  /// Lets [milliseconds] pass in frames of ten.
  void pass(int milliseconds) {
    for (var i = 0; i < milliseconds; i += 10) {
      crop.advance(const Duration(milliseconds: 10));
    }
  }

  /// Milliseconds until the crop is idle, to ten.
  int settle() {
    var passed = 0;
    while (phase is CropPhase$Settling && passed < 5000) {
      crop.advance(const Duration(milliseconds: 10));
      passed += 10;
    }
    return passed;
  }

  /// One finger from [from] by [by], left down.
  void drag(Offset from, Offset by) {
    crop.pointerDown(CanvasPointer(1, from));
    for (var i = 1; i <= 10; i++) {
      crop.pointerMove(CanvasPointer(1, from + by * (i / 10)));
    }
  }

  void up([int pointer = 1]) =>
      crop.pointerUp(CanvasPointer(pointer, Offset.zero));

  /// Two fingers about [focus] that move apart [scale] times, left down.
  void pinch(double scale, {Offset focus = const Offset(200, 200)}) {
    crop
      ..pointerDown(CanvasPointer(1, focus - const Offset(20, 0)))
      ..pointerDown(CanvasPointer(2, focus + const Offset(20, 0)))
      ..pointerMove(CanvasPointer(1, focus - Offset(20 * scale, 0)))
      ..pointerMove(CanvasPointer(2, focus + Offset(20 * scale, 0)));
  }

  void liftBoth() => crop
    ..pointerUp(const CanvasPointer(1, Offset.zero))
    ..pointerUp(const CanvasPointer(2, Offset.zero));

  /// Turns the wheel to about [degrees] more in one drag.
  void wheel(double degrees) => crop
    ..startWheel()
    ..moveWheel(-degrees / crop.policy.wheel.degreesPerPixel)
    ..endWheel();
}
