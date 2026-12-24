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
