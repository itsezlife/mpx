import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust_controller.dart';
import 'package:mpx_editor/src/adjust/adjust_scene.dart';
import 'package:mpx_editor/src/adjust/adjust_slider.dart';
import 'package:mpx_editor/src/adjust/adjust_state.dart';
import 'package:mpx_editor/src/canvas/canvas_pointer.dart';
import 'package:mpx_editor/src/canvas/canvas_tool.dart';
import 'package:mpx_editor/src/canvas/canvas_view.dart';

/// The colour controls' hand on the picture: what fingers over it do, by the
/// section that is open.
///
/// | Open section | One finger | Two fingers |
/// | --- | --- | --- |
/// | curves | up and down: the tone of the fifth it came down in | the canvas zooms |
/// | blur, with one picked | near the centre moves it, at a line moves the line, beside a band turns it, else compares | size the region |
/// | any other | compares | the canvas zooms |
///
/// It is apart from the [AdjustController], whose own pointers are those on
/// the sliders. Give it to the canvas as its tool while the controls are open.
final class AdjustCanvas with CanvasTool {
  /// Creates the hand of [adjust] on an upright original of [source].
  AdjustCanvas(this.adjust, {required MediaDimensions source})
    : _source = source {
    adjust.addListener(_draw);
  }

  /// How far from the centre or a line of the blur a finger still holds it.
  static const double _slack = 30;

  /// The pointer the controller hears of for a trackpad's gesture.
  static const int _trackpad = -1;

  /// The controls it works on.
  final AdjustController adjust;
  final MediaDimensions _source;

  final ValueNotifier<AdjustScene?> _scene = ValueNotifier(null);
  CanvasView? _view;

  /// The taken pointers and where they are.
  final Map<int, Offset> _down = {};
  _Grab? _grab;

  /// What to draw over the picture; null for nothing.
  ValueListenable<AdjustScene?> get scene => _scene;

  /// Stops listening to the controller. That one is not disposed.
  void dispose() {
    adjust.removeListener(_draw);
    _scene.dispose();
  }

  @override
  void viewChanged(CanvasView? view) {
    if (view == null) _release();
    _view = view;
    _draw();
  }

  // --- Pointers ---------------------------------------------------------------

  @override
  bool pointerDown(CanvasPointer pointer) {
    if (_view == null) return false;
    final taken = _down.isEmpty ? _takeFirst(pointer) : _takeMore(pointer);
    if (taken) _down[pointer.id] = pointer.position;
    return taken;
  }

  bool _takeFirst(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    if (_curveArea case final area? when area.contains(position)) {
      final fifth = (position.dx - area.left) * 5 ~/ area.width;
      final level = ToneLevel.values[fifth.clamp(0, 4)];
      if (!adjust.curveDown(id, level)) return false;
      _grab = _Grab$Curve(id);
      return true;
    }
    if (_openBlur case final blur?) {
      final handle = _handleAt(blur, position);
      if (handle != null && adjust.blurDown(id, handle)) {
        _grab = _Grab$Blur(
          id,
          handle: handle,
          from: _toSource(position),
          blur: blur,
        );
        return true;
      }
    }
    if (!adjust.pictureDown(id)) return false;
    _grab = _Grab$Compare(id);
    return true;
  }

  // A second finger sizes the blur, wherever the first one is; a third does
  // nothing, but must not move the picture.
  bool _takeMore(CanvasPointer pointer) {
    if (_openBlur == null) return false;
    final grab = _grab;
    if (grab == null || grab is _Grab$Size) return true;
    final first = grab.pointer;
    final span = (pointer.position - _down[first]!).distance;
    if (grab is _Grab$Compare) adjust.pointerUp(first);
    if (!adjust.blurDown(first, AdjustBlurHandle.size)) return false;
    _grab = _Grab$Size(
      first,
      second: pointer.id,
      span: math.max(span, 1),
      blur: _openBlur!,
    );
    return true;
  }

  @override
  void pointerMove(CanvasPointer pointer) {
    final CanvasPointer(:id, :position) = pointer;
    final before = _down[id];
    if (before == null || !position.isFinite) return;
    _down[id] = position;
    switch (_grab) {
      case _Grab$Curve(pointer: final held) when held == id:
        adjust.curveMove(id, before.dy - position.dy);
      case final _Grab$Blur grab when grab.pointer == id:
        adjust.blurMove(id, _dragged(grab, position));
      case final _Grab$Size grab when id == grab.pointer || id == grab.second:
        final span = (_down[grab.second]! - _down[grab.pointer]!).distance;
        adjust.blurMove(grab.pointer, _sized(grab.blur, span / grab.span));
      case _:
        break;
    }
  }

  @override
  void pointerUp(CanvasPointer pointer) => _leave(pointer.id, adjust.pointerUp);

  @override
  void pointerCancel(int pointer) => _leave(pointer, adjust.pointerCancel);

  // The first of two fingers to leave ends what they did; the other holds
  // nothing from then on, so nothing jumps to it.
  void _leave(int pointer, ValueChanged<int> end) {
    if (_down.remove(pointer) == null) return;
    final grab = _grab;
    final isHeld =
        grab?.pointer == pointer ||
        grab is _Grab$Size && grab.second == pointer;
    if (!isHeld) return;
    _grab = null;
    end(grab!.pointer);
  }

  void _release() {
    if (_grab case final grab?) adjust.pointerUp(grab.pointer);
    _grab = null;
    _down.clear();
  }

  @override
  MouseCursor hover(CanvasPointer? pointer) {
    if (pointer == null || _view == null) return MouseCursor.defer;
    final blur = _openBlur;
    if (blur == null || _handleAt(blur, pointer.position) == null) {
      return MouseCursor.defer;
    }
    return SystemMouseCursors.grab;
  }

  // --- Trackpad ---------------------------------------------------------------

  @override
  bool startTransform(Offset focus) {
    final blur = _openBlur;
    if (_view == null || blur == null || _down.isNotEmpty) return false;
    if (!adjust.blurDown(_trackpad, AdjustBlurHandle.size)) return false;
    _grab = _Grab$Size(_trackpad, second: _trackpad, span: 1, blur: blur);
    return true;
  }

  @override
  void updateTransform({
    Offset pan = Offset.zero,
    double scale = 1,
    double rotation = 0,
  }) {
    final grab = _grab;
    if (grab is! _Grab$Size || grab.pointer != _trackpad) return;
    final sized = _sized(grab.blur, scale);
    final turn = _isMirrored ? -rotation : rotation;
    adjust.blurMove(
      _trackpad,
      grab.blur.shape == RegionalBlurShape.linear
          ? sized.copyWith(
              angle: EditAngle.radians(grab.blur.angle.radians + turn),
            )
          : sized,
    );
  }

  @override
  void endTransform() {
    if (_grab?.pointer != _trackpad) return;
    _grab = null;
    adjust.pointerUp(_trackpad);
  }

  // --- The blur ---------------------------------------------------------------

  // Of the original's shorter side: what the blur's measures are parts of.
  double get _side => math.min(_source.width, _source.height).toDouble();

  RegionalBlur? get _openBlur =>
      adjust.value.section == AdjustSection.blur ? adjust.value.blur : null;

  Offset _toSource(Offset position) => _view!.toSource(position);

  bool get _isMirrored {
    final matrix = _view!.matrix;
    return matrix[0] * matrix[5] - matrix[1] * matrix[4] < 0;
  }

  Offset _centerOf(RegionalBlur blur) =>
      Offset(blur.centerX * _source.width, blur.centerY * _source.height);

  // Across the band, in source space.
  static Offset _acrossOf(RegionalBlur blur) =>
      Offset(-math.sin(blur.angle.radians), math.cos(blur.angle.radians));

  // How far [place] is from what [blur] leaves sharp, in source pixels.
  double _wayTo(RegionalBlur blur, Offset place) {
    final way = place - _centerOf(blur);
    if (blur.shape == RegionalBlurShape.radial) return way.distance;
    final across = _acrossOf(blur);
    return (way.dx * across.dx + way.dy * across.dy).abs();
  }

  AdjustBlurHandle? _handleAt(RegionalBlur blur, Offset position) {
    final scale = _view!.scale;
    final place = _toSource(position);
    if ((place - _centerOf(blur)).distance * scale <= _slack) {
      return AdjustBlurHandle.center;
    }
    final way = _wayTo(blur, place);
    final toInner = (way - blur.falloff * _side).abs() * scale;
    final toOuter = (way - blur.size * _side).abs() * scale;
    if (math.min(toInner, toOuter) <= _slack) {
      return toInner < toOuter
          ? AdjustBlurHandle.falloff
          : AdjustBlurHandle.size;
    }
    return blur.shape == RegionalBlurShape.linear
        ? AdjustBlurHandle.angle
        : null;
  }

  // From where the drag began, not from the last move: no error adds up.
  RegionalBlur _dragged(_Grab$Blur grab, Offset position) {
    final _Grab$Blur(:blur, :from) = grab;
    final place = _toSource(position);
    double grown() => (_wayTo(blur, place) - _wayTo(blur, from)) / _side;
    switch (grab.handle) {
      case AdjustBlurHandle.center:
        final center = _centerOf(blur) + place - from;
        return blur.copyWith(
          centerX: center.dx / _source.width,
          centerY: center.dy / _source.height,
        );
      case AdjustBlurHandle.falloff:
        return blur.copyWith(
          falloff: math.min(
            blur.falloff + grown(),
            blur.size - RegionalBlur.minEdge,
          ),
        );
      case AdjustBlurHandle.size:
        return blur.copyWith(size: blur.size + grown());
      case AdjustBlurHandle.angle:
        final center = _centerOf(blur);
        return blur.copyWith(
          angle: EditAngle.radians(
            blur.angle.radians +
                (place - center).direction -
                (from - center).direction,
          ),
        );
    }
  }

  // Both lines at once. No farther than the picture is long: a line out of
  // reach could not be taken back.
  RegionalBlur _sized(RegionalBlur blur, double by) {
    final most = math.max(_source.width, _source.height) / _side;
    final ratio = by.clamp(0.0, math.max(1, most / blur.size));
    return blur.copyWith(
      size: blur.size * ratio,
      falloff: blur.falloff * ratio,
    );
  }

  // --- The curves -------------------------------------------------------------

  // The picture as far as it is in sight: zoomed, its fifths stay in reach.
  Rect? get _curveArea {
    final view = _view;
    if (view == null || adjust.value.section != AdjustSection.curves) {
      return null;
    }
    final area = view.result.intersect(view.area);
    return area.isEmpty ? null : area;
  }

  // --- The scene --------------------------------------------------------------

  void _draw() => _scene.value = _view == null ? null : _sceneOf(adjust.value);

  AdjustScene? _sceneOf(AdjustState state) {
    final phase = state.phase;
    if (phase is AdjustPhase$Comparing) return null;
    if (_curveArea case final area?) {
      return AdjustScene$Curves(
        area: area,
        curves: state.part?.curves ?? ToneCurves.linear,
        channel: state.channel,
        held: phase is AdjustPhase$Curving ? phase.level : null,
      );
    }
    final blur = _openBlur;
    if (blur == null) return null;
    final view = _view!;
    final center = view.toCanvas(_centerOf(blur));
    final beside = view.toCanvas(_centerOf(blur) + _acrossOf(blur));
    return AdjustScene$Blur(
      shape: blur.shape,
      center: center,
      across: (beside - center) / view.scale,
      inner: blur.falloff * _side * view.scale,
      outer: blur.size * _side * view.scale,
      held: phase is AdjustPhase$Blurring ? phase.handle : null,
    );
  }
}

/// What the first finger on the picture holds.
sealed class _Grab {
  const _Grab(this.pointer);

  /// The one the controller knows it by.
  final int pointer;
}

final class _Grab$Compare extends _Grab {
  const _Grab$Compare(super.pointer);
}

final class _Grab$Curve extends _Grab {
  const _Grab$Curve(super.pointer);
}

final class _Grab$Blur extends _Grab {
  const _Grab$Blur(
    super.pointer, {
    required this.handle,
    required this.from,
    required this.blur,
  });

  final AdjustBlurHandle handle;

  /// Where it came down, in source space.
  final Offset from;

  /// The blur as it was then.
  final RegionalBlur blur;
}

final class _Grab$Size extends _Grab {
  const _Grab$Size(
    super.pointer, {
    required this.second,
    required this.span,
    required this.blur,
  });

  final int second;

  /// How far apart the two were at the start.
  final double span;

  /// The blur as it was then.
  final RegionalBlur blur;
}
