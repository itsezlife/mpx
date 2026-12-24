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
  /// [policy] is the platform's when null.
  AdjustController({
    AdjustPart? part,
    AdjustPolicy? policy,
    AdjustSupport support = AdjustReach.still,
  }) : _policy = policy ?? AdjustPolicy.forEnvironment(_environment),
       _support = support {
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
    _dropTimers();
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

  /// The slider tools, in their order, without what is not drawn here.
  List<AdjustTool> get tools => [
    for (final tool in _policy.tools)
      if (_support.tools.contains(tool)) tool,
  ];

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
    _dropTimers();
    _state.dispose();
  }

  // --- Commands ---------------------------------------------------------------

  /// Sets [tool] to [value], -1 or 0 to 1, as one step: for a control that is
  /// not dragged. Nothing when the tool is not drawn here.
  void setValue(AdjustTool tool, double value) {
    if (!_isIdle || !_support.tools.contains(tool)) return;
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
      part: _part,
      tints: _tints,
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
    _hold = _Hold$Picture(pointer);
    _publish();
    return true;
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
    if (hold case _Hold$Slider(:final part, :final tints)) {
      _part = part;
      _tints = tints;
      _dropTimers();
    }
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

  double _valueOf(AdjustSlider slider) => _buildState().valueOf(slider);

  bool _takes(AdjustSlider slider) => switch (slider) {
    AdjustSlider$Tool(:final tool) => _support.tools.contains(tool),
    // Without a colour there is nothing to be strong.
    AdjustSlider$Tint(:final range) =>
      _support.tints && _tints.containsKey(range),
  };

  void _adopt(AdjustPart? part) {
    _part = part == null || part.isIdentity ? null : part;
    _tints = _part?.tints ?? const {};
  }

  void _set(AdjustSlider slider, double value) {
    final before = _valueOf(slider);
    switch (slider) {
      case AdjustSlider$Tool(:final tool):
        _take((_part ?? AdjustPart()).withValue(tool, value));
      case AdjustSlider$Tint(:final range):
        _setTint(range, AdjustTint(_tints[range]!.color, intensity: value));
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
    },
    tints: _tints,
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

/// What a pointer holds, from down to up.
sealed class _Hold {
  const _Hold(this.pointer);

  final int pointer;
}

final class _Hold$Slider extends _Hold {
  const _Hold$Slider(
    super.pointer, {
    required this.slider,
    required this.track,
    required this.offset,
    required this.part,
    required this.tints,
  });

  final AdjustSlider slider;
  final AdjustTrack track;

  /// From the thumb's centre to the finger.
  final double offset;

  // As they were before.
  final AdjustPart? part;
  final Map<AdjustTintRange, AdjustTint> tints;
}

final class _Hold$Picture extends _Hold {
  const _Hold$Picture(super.pointer);
}
