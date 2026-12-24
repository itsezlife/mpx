import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust_policy.dart';
import 'package:mpx_editor/src/adjust/adjust_reach.dart';
import 'package:mpx_editor/src/adjust/adjust_slider.dart';
import 'package:mpx_editor/src/adjust/adjust_state.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// The colour changes of one picture, without a widget: their state, their
/// commands and what fingers do to the sliders.
///
/// It takes and gives the recipe's [AdjustPart] and knows nothing of the rest
/// of the recipe:
///
/// ```dart
/// final adjust = AdjustController();
/// adjust.addListener(() {
///   preview.recipe = preview.recipe.withAdjust(adjust.value.shown);
/// });
/// adjust.setValue(AdjustTool.contrast, 0.3);
/// ```
///
/// The [value] changes with every move of a finger, never later: the picture
/// follows each one, the last one too. What happens once (a finished step, a
/// notch) comes through [addEventListener].
///
/// One pointer holds one thing. While it does, other pointers and commands
/// are dropped, not queued.
final class AdjustController implements ValueListenable<AdjustState> {
  /// Creates the controls over [part] (null for no changes).
  ///
  /// [support] is what the picture's renderer draws; nothing else is offered.
  /// [policy] is the platform's when null, [hasFace] as the property.
  AdjustController({
    AdjustPart? part,
    bool hasFace = false,
    AdjustPolicy? policy,
    AdjustSupport support = AdjustReach.still,
  }) : _policy = policy ?? AdjustPolicy.forEnvironment(_environment),
       _support = support,
       _hasFace = hasFace {
    _section = sections.firstOrNull?.first ?? AdjustSection.tools;
    _adopt(part);
    _reported = _part;
    _state = ValueNotifier(_buildState());
  }

  static EditEnvironment get _environment => EditEnvironment(
    platform: EditPlatform.from(defaultTargetPlatform),
    width: EditWidthClass.narrow,
    input: EditInputClass.forPlatform(defaultTargetPlatform),
  );

  AdjustPolicy _policy;
  final AdjustSupport _support;

  late final ValueNotifier<AdjustState> _state;
  final ObserverList<ValueChanged<AdjustEvent>> _listeners = ObserverList();

  AdjustPart? _part;
  // As in [AdjustState.tints]: what the part forgets at an intensity of 0.
  Map<AdjustTintRange, AdjustTint> _tints = const {};
  // As in [AdjustState.blur], and the last one there was: picked again, it is
  // where it was.
  RegionalBlur? _blur;
  RegionalBlur? _lastBlur;
  late AdjustSection _section;
  CurveChannel _channel = CurveChannel.all;
  bool _hasFace;
  AdjustPart? _reported;
  _Hold? _hold;

  AdjustSlider? _readout;
  Timer? _readoutEnd;
  Timer? _overlaysBack;

  // --- What it is -------------------------------------------------------------

  @override
  AdjustState get value => _state.value;

  /// How the controls answer. Another policy ends what is going on.
  AdjustPolicy get policy => _policy;
  set policy(AdjustPolicy policy) {
    if (policy == _policy) return;
    _finish();
    _policy = policy;
    if (!_offers(_section)) {
      _section = sections.firstOrNull?.first ?? AdjustSection.tools;
    }
    _dropTimers();
    _publish();
  }

  /// Whether the picture shows a face, which [AdjustTool.skin] needs to be
  /// offered. No package here finds one: the host's face detector does, and
  /// may answer late. Without one it stays false.
  bool get hasFace => _hasFace;
  set hasFace(bool hasFace) {
    if (hasFace == _hasFace) return;
    _hasFace = hasFace;
    _publish();
  }

  /// The tabs of the controls, without what is not drawn here.
  List<Set<AdjustSection>> get sections => [
    for (final section in _policy.sections)
      if (section.where(_isDrawn).toSet() case final drawn
          when drawn.isNotEmpty)
        drawn,
  ];

  bool _isDrawn(AdjustSection section) => switch (section) {
    AdjustSection.tools => tools.isNotEmpty,
    AdjustSection.tints => _support.tints,
    AdjustSection.blur => _support.blur,
    AdjustSection.curves => _support.curves,
  };

  bool _offers(AdjustSection section) =>
      sections.any((tab) => tab.contains(section));

  /// The slider tools, in their order, without what is not drawn here and
  /// without skin where there is no face.
  List<AdjustTool> get tools => [
    for (final tool in _policy.tools)
      if (_takesTool(tool)) tool,
  ];

  bool _takesTool(AdjustTool tool) =>
      _support.tools.contains(tool) && (tool != AdjustTool.skin || _hasFace);

  /// The number to show for [slider].
  int numberOf(AdjustSlider slider) =>
      _policy.scale.numberOf(value.valueOf(slider), slider);

  /// Where the centre of [slider]'s thumb is on [track].
  double thumbOf(AdjustSlider slider, AdjustTrack track) => track.positionOf(
    value.valueOf(slider),
    slider,
    restsAtZero: _policy.restsAtZero,
  );

  @override
  void addListener(VoidCallback listener) => _state.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _state.removeListener(listener);

  /// Calls [listener] for every [AdjustEvent], after the [value] it comes
  /// with.
  void addEventListener(ValueChanged<AdjustEvent> listener) =>
      _listeners.add(listener);

  /// Stops calling [listener].
  void removeEventListener(ValueChanged<AdjustEvent> listener) =>
      _listeners.remove(listener);

  /// Releases the controller.
  void dispose() {
    _hold = null;
    _dropTimers();
    _state.dispose();
  }

  // --- Commands ---------------------------------------------------------------

  /// Opens [section], which a finger on the picture works on from now on.
  /// Nothing when it is not there.
  void open(AdjustSection section) {
    if (!_isIdle || !_offers(section)) return;
    _section = section;
    _publish();
  }

  /// Opens the curve of [channel].
  void pickChannel(CurveChannel channel) {
    if (!_isIdle) return;
    _channel = channel;
    _publish();
  }

  /// Sets [level] of the open curve to [value], 0 to 1, as one step: for a
  /// control that is not dragged.
  void setLevel(ToneLevel level, double value) {
    if (!_isIdle || !_offers(AdjustSection.curves)) return;
    _setLevel(level, value);
    _end();
  }

  /// A double tap on the curves: takes the open one back to a straight line
  /// where the policy does that.
  void doubleTapCurve() {
    if (!_isIdle || !_policy.doubleTapResets) return;
    _setCurve(ToneCurve.linear);
    _end();
  }

  /// Picks a blur of [shape], or none. It is where the one before it was, and
  /// as the policy says where there was none.
  void pickBlur(RegionalBlurShape? shape) {
    if (!_isIdle || !_offers(AdjustSection.blur)) return;
    if (shape == null) {
      _setBlur(null);
    } else {
      final last = _blur ?? _lastBlur;
      final intensity = switch (last?.intensity) {
        final intensity? when intensity >= AdjustPart.threshold => intensity,
        _ => _policy.blurIntensity,
      };
      _setBlur(
        last?.copyWith(shape: shape, intensity: intensity) ??
            RegionalBlur(
              shape: shape,
              size: _policy.blurSize,
              falloff: _policy.blurFalloff,
              angle: EditAngle.zero,
              intensity: intensity,
            ),
      );
    }
    _end();
  }

  /// Sets [tool] to [value], -1 or 0 to 1, as one step: for a control that is
  /// not dragged. Nothing when the tool is not drawn here.
  void setValue(AdjustTool tool, double value) {
    if (!_isIdle || !_takesTool(tool)) return;
    _set(AdjustSlider.tool(tool), value);
    _end();
  }

  /// Picks [color] for the tint of [range], or none. It keeps the intensity
  /// of the tint before it, and gets the policy's where there was none.
  void pickTint(AdjustTintRange range, EditColor? color) {
    if (!_isIdle || !_support.tints) return;
    final intensity = switch (_tints[range]?.intensity) {
      final intensity? when intensity >= AdjustPart.threshold => intensity,
      _ => _policy.tintIntensity,
    };
    _setTint(
      range,
      color == null ? null : AdjustTint(color, intensity: intensity),
    );
    _end();
  }

  /// A double tap on [slider]: takes it back to 0 where the policy does that.
  /// A tint keeps its colour picked.
  void doubleTap(AdjustSlider slider) {
    if (!_isIdle || !_policy.doubleTapResets || !_takes(slider)) return;
    _set(slider, 0);
    _end();
  }

  /// Drops every colour change, as one step.
  void reset() {
    if (!_isIdle) return;
    _adopt(null);
    _end();
  }

  /// Takes [part] as it is, from a history or a cancelled tool: at once,
  /// without a step, dropping what is going on.
  void restore(AdjustPart? part) {
    _hold = null;
    _dropTimers();
    _adopt(part);
    _reported = _part;
    _publish();
  }

  // --- Pointers ---------------------------------------------------------------

  /// [pointer] came down at [position] of [slider], which lies along [track].
  /// Returns whether it holds the slider; when not, it may scroll the list
  /// the slider is in, and its moves are ignored here.
  bool sliderDown(
    int pointer,
    AdjustSlider slider,
    double position, {
    required AdjustTrack track,
  }) {
    if (!_isIdle || !position.isFinite || !_takes(slider)) return false;
    final thumb = thumbOf(slider, track);
    final isOnThumb =
        (position - thumb).abs() <= track.thumb / 2 + _policy.thumbSlack;
    if (_policy.grip == AdjustGrip.thumb && !isOnThumb) return false;
    final comes = _policy.grip == AdjustGrip.jump && !isOnThumb;
    _hold = _Hold$Slider(
      pointer,
      slider: slider,
      track: track,
      offset: comes ? 0 : position - thumb,
      before: _values,
    );
    if (comes) {
      _slide(position);
    } else {
      _publish();
    }
    return true;
  }

  /// [pointer] came down on the picture, away from anything it could hold.
  /// Returns whether it is taken: the picture shows without the colour
  /// changes until it leaves.
  bool pictureDown(int pointer) {
    if (!_isIdle || !_policy.compares) return false;
    _hold = _Hold$Picture(pointer, before: _values);
    _publish();
    return true;
  }

  /// [pointer] came down on [handle] of the regional blur. Returns whether it
  /// holds it. What it does is worked out by who knows where the picture is
  /// (`AdjustCanvas`).
  ///
  /// One that already holds the blur may go over to another handle; what it
  /// did stays a part of the same step.
  bool blurDown(int pointer, AdjustBlurHandle handle) {
    final hold = _hold;
    final goesOver = hold is _Hold$Blur && hold.pointer == pointer;
    if (!goesOver && !_isIdle || _blur == null) return false;
    _hold = _Hold$Blur(
      pointer,
      handle: handle,
      before: goesOver ? hold.before : _values,
    );
    _publish();
    return true;
  }

  /// [pointer], which holds the regional blur, made it [blur].
  void blurMove(int pointer, RegionalBlur blur) {
    if (_hold case _Hold$Blur(pointer: final held) when held == pointer) {
      _setBlur(blur);
      _publish();
    }
  }

  /// [pointer] came down on [level] of the open curve. Returns whether it
  /// holds it.
  bool curveDown(int pointer, ToneLevel level) {
    if (!_isIdle || !_offers(AdjustSection.curves)) return false;
    _hold = _Hold$Curve(
      pointer,
      level: level,
      value: _curves.of(_channel).of(level),
      before: _values,
    );
    _publish();
    return true;
  }

  /// [pointer], which holds a tone of the open curve, went [up] by so many
  /// logical pixels since it was last heard of.
  void curveMove(int pointer, double up) {
    final hold = _hold;
    if (hold is! _Hold$Curve || hold.pointer != pointer || !up.isFinite) {
      return;
    }
    // Kept apart from the curve, which rounds: many small moves are as far as
    // a large one. It stops at the ends, so the way back starts at once.
    hold.value = (hold.value + up / _policy.curvePace / 100).clamp(0.0, 1.0);
    _setLevel(hold.level, hold.value);
    _publish();
  }

  /// [pointer] moved to [position], in the coordinates it came down in.
  void pointerMove(int pointer, double position) {
    if (_hold case _Hold$Slider(
      pointer: final held,
    ) when held == pointer && position.isFinite) {
      _slide(position);
    }
  }

  /// [pointer] left the screen: what it did stays, as one step.
  void pointerUp(int pointer) {
    if (_hold?.pointer == pointer) _finish();
  }

  /// [pointer] was taken away by something else: what it did is undone.
  void pointerCancel(int pointer) {
    final hold = _hold;
    if (hold == null || hold.pointer != pointer) return;
    _hold = null;
    _part = hold.before.part;
    _tints = hold.before.tints;
    _blur = hold.before.blur;
    if (hold is _Hold$Slider) _dropTimers();
    _publish();
  }

  void _slide(double position) {
    final hold = _hold! as _Hold$Slider;
    final slider = hold.slider;
    final before = _valueOf(slider);
    _set(
      slider,
      _policy.scale.snap(
        hold.track.valueAt(
          position - hold.offset,
          slider,
          restsAtZero: _policy.restsAtZero,
        ),
        slider,
      ),
    );
    _publish();
    final after = _valueOf(slider);
    if (!_policy.notches || after == before) return;
    final isEnd = after == slider.min || after == slider.max;
    if (isEnd || after == 0) _tell(AdjustEvent$Notch(isEnd: isEnd));
  }

  // --- The value --------------------------------------------------------------

  bool get _isIdle => _hold == null;

  _Values get _values => (part: _part, tints: _tints, blur: _blur);

  ToneCurves get _curves => _part?.curves ?? ToneCurves.linear;

  double _valueOf(AdjustSlider slider) => _buildState().valueOf(slider);

  bool _takes(AdjustSlider slider) => switch (slider) {
    AdjustSlider$Tool(:final tool) => _takesTool(tool),
    // Without a colour there is nothing to be strong.
    AdjustSlider$Tint(:final range) =>
      _support.tints && _tints.containsKey(range),
    AdjustSlider$Blur() => _support.blur && _blur != null,
  };

  void _adopt(AdjustPart? part) {
    _part = part == null || part.isIdentity ? null : part;
    _tints = _part?.tints ?? const {};
    _blur = _part?.blur;
    _lastBlur = _blur ?? _lastBlur;
  }

  void _set(AdjustSlider slider, double value) {
    final before = _valueOf(slider);
    switch (slider) {
      case AdjustSlider$Tool(:final tool):
        _take((_part ?? AdjustPart()).withValue(tool, value));
      case AdjustSlider$Tint(:final range):
        _setTint(range, AdjustTint(_tints[range]!.color, intensity: value));
      case AdjustSlider$Blur():
        _setBlur(_blur!.copyWith(intensity: value));
    }
    if (_valueOf(slider) != before) _startTimers(slider);
  }

  void _setTint(AdjustTintRange range, AdjustTint? tint) {
    _tints = Map.unmodifiable({
      for (final MapEntry(:key, :value) in _tints.entries)
        if (key != range) key: value,
      range: ?tint,
    });
    _take((_part ?? AdjustPart()).withTint(range, tint));
  }

  void _setBlur(RegionalBlur? blur) {
    _blur = blur;
    _lastBlur = blur ?? _lastBlur;
    _take((_part ?? AdjustPart()).withBlur(blur));
  }

  void _setLevel(ToneLevel level, double value) =>
      _setCurve(_curves.of(_channel).withLevel(level, value));

  void _setCurve(ToneCurve curve) => _take(
    (_part ?? AdjustPart()).withCurves(_curves.withChannel(_channel, curve)),
  );

  void _take(AdjustPart part) => _part = part.isIdentity ? null : part;

  void _finish() {
    _hold = null;
    _end();
  }

  // The end of a drag or a command: a step when the colours are others.
  void _end() {
    _publish();
    if (_part == _reported) return;
    _reported = _part;
    _tell(AdjustEvent$Step(_part));
  }

  // --- Telling ----------------------------------------------------------------

  void _startTimers(AdjustSlider slider) {
    if (_policy.readout case final readout?) {
      _readout = slider;
      _readoutEnd?.cancel();
      _readoutEnd = Timer(readout, () {
        _readout = null;
        _publish();
      });
    }
    if (_policy.overlaysHide case final hide?) {
      _overlaysBack?.cancel();
      _overlaysBack = Timer(hide, () {
        _overlaysBack = null;
        _publish();
      });
    }
  }

  void _dropTimers() {
    _readoutEnd?.cancel();
    _readout = null;
    _overlaysBack?.cancel();
    _overlaysBack = null;
  }

  AdjustState _buildState() => AdjustState(
    part: _part,
    phase: switch (_hold) {
      null => const AdjustPhase$Idle(),
      _Hold$Slider(:final slider) => AdjustPhase$Sliding(slider),
      _Hold$Picture() => const AdjustPhase$Comparing(),
      _Hold$Blur(:final handle) => AdjustPhase$Blurring(handle),
      _Hold$Curve(:final level) => AdjustPhase$Curving(_channel, level),
    },
    tints: _tints,
    blur: _blur,
    section: _section,
    channel: _channel,
    hasFace: _hasFace,
    readout: _readout,
    overlaysHidden: _overlaysBack != null,
  );

  void _publish() => _state.value = _buildState();

  void _tell(AdjustEvent event) {
    for (final listener in _listeners.toList()) {
      listener(event);
    }
  }
}

/// The colours, with what the part leaves out.
typedef _Values = ({
  AdjustPart? part,
  Map<AdjustTintRange, AdjustTint> tints,
  RegionalBlur? blur,
});

/// What a pointer holds, from down to up.
sealed class _Hold {
  _Hold(this.pointer, {required this.before});

  final int pointer;

  /// What a pointer that is taken away goes back to.
  final _Values before;
}

final class _Hold$Slider extends _Hold {
  _Hold$Slider(
    super.pointer, {
    required this.slider,
    required this.track,
    required this.offset,
    required super.before,
  });

  final AdjustSlider slider;
  final AdjustTrack track;

  /// From the thumb's centre to the finger.
  final double offset;
}

final class _Hold$Picture extends _Hold {
  _Hold$Picture(super.pointer, {required super.before});
}

final class _Hold$Blur extends _Hold {
  _Hold$Blur(super.pointer, {required this.handle, required super.before});

  final AdjustBlurHandle handle;
}

final class _Hold$Curve extends _Hold {
  _Hold$Curve(
    super.pointer, {
    required this.level,
    required this.value,
    required super.before,
  });

  final ToneLevel level;

  /// Where the finger has the tone, unrounded.
  double value;
}
