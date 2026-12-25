import 'dart:typed_data';
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

/// Plays the sliders and the finger of the colour controls. A slider's thumb
/// is 20 wide and goes from 100 to 300, so its middle is 200.
final class AdjustDriver {
  AdjustDriver(
    AdjustPolicy policy, {
    AdjustPart? part,
    AdjustSupport support = AdjustReach.still,
  }) : adjust = AdjustController(part: part, policy: policy, support: support) {
    adjust.addEventListener(events.add);
  }

  static const track = AdjustTrack(start: 100, end: 300, thumb: 20);
  static const exposure = AdjustSlider.tool(AdjustTool.exposure);
  static const fade = AdjustSlider.tool(AdjustTool.fade);
  static const shadowsTint = AdjustSlider.tint(AdjustTintRange.shadows);

  static const red = EditColor(0xFFFF0000);
  static const blue = EditColor(0xFF0000FF);

  final AdjustController adjust;
  final List<AdjustEvent> events = [];

  AdjustState get state => adjust.value;
  int get steps => events.whereType<AdjustEvent$Step>().length;
  int get notches => events.whereType<AdjustEvent$Notch>().length;

  double thumb(AdjustSlider slider) => adjust.thumbOf(slider, track);

  bool down(double position, {AdjustSlider on = exposure, int pointer = 1}) =>
      adjust.sliderDown(pointer, on, position, track: track);

  void move(double position, {int pointer = 1}) =>
      adjust.pointerMove(pointer, position);

  void up({int pointer = 1}) => adjust.pointerUp(pointer);

  /// A whole drag of [slider] by its thumb to [position].
  void drag(AdjustSlider slider, double position) {
    down(thumb(slider), on: slider);
    move(position);
    up();
  }
}

/// Plays fingers on the canvas over an [AdjustController]: a 400 x 300 picture
/// shown whole, one logical pixel to a source pixel, 50 below the top.
final class AdjustCanvasDriver {
  AdjustCanvasDriver(
    AdjustPolicy policy, {
    AdjustPart? part,
    AdjustSection? section,
    CanvasView? view,
  }) : adjust = AdjustController(part: part, policy: policy) {
    canvas = AdjustCanvas(adjust, source: source)..viewChanged(view ?? whole);
    adjust.addEventListener(events.add);
    if (section != null) adjust.open(section);
  }

  static const source = MediaDimensions(400, 300);

  /// The view of the picture at [matrix]'s place.
  static CanvasView viewOf(List<double> matrix) => CanvasView(
    size: const Size(400, 400),
    area: const Rect.fromLTWH(0, 0, 400, 400),
    result: const Rect.fromLTWH(0, 50, 400, 300),
    matrix: Float64List.fromList(matrix),
  );

  static final whole = viewOf([
    ...[1, 0, 0, 0],
    ...[0, 1, 0, 0],
    ...[0, 0, 1, 0],
    ...[0, 50, 0, 1],
  ]);

  static final mirrored = viewOf([
    ...[-1, 0, 0, 0],
    ...[0, 1, 0, 0],
    ...[0, 0, 1, 0],
    ...[400, 50, 0, 1],
  ]);

  final AdjustController adjust;
  late final AdjustCanvas canvas;
  final List<AdjustEvent> events = [];

  AdjustState get state => adjust.value;
  RegionalBlur get blur => state.blur!;
  AdjustScene$Blur get blurScene => canvas.scene.value! as AdjustScene$Blur;
  int get steps => events.whereType<AdjustEvent$Step>().length;

  bool down(double x, double y, {int pointer = 1}) =>
      canvas.pointerDown(CanvasPointer(pointer, Offset(x, y)));

  void move(double x, double y, {int pointer = 1}) =>
      canvas.pointerMove(CanvasPointer(pointer, Offset(x, y)));

  void up({int pointer = 1}) =>
      canvas.pointerUp(CanvasPointer(pointer, Offset.zero));

  void dispose() {
    canvas.dispose();
    adjust.dispose();
  }
}
