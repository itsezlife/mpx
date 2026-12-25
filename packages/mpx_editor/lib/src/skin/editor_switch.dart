import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

/// One set of controls in the place of another. The next one comes only once
/// the other is gone: there is never more than one of them, so they neither lie
/// over each other nor take the same press.
///
/// It switches when [id] is another. Changed again on the way, it goes to the
/// last one, and turns back where that is the one still seen. What goes takes
/// no pointer, no focus and is not read out.
///
/// ```dart
/// EditorSwitch(
///   id: section,
///   motion: look.motion.drawRow,
///   child: switch (section) { ... },
/// )
/// ```
///
/// Give it a clip where a [motion] takes the controls out of their place.
class EditorSwitch extends StatefulWidget {
  /// Shows [child], which is the one of [id].
  const EditorSwitch({
    required this.id,
    required this.motion,
    required this.child,
    this.calm = Duration.zero,
    super.key,
  });

  /// Which controls they are; compared with `==`.
  final Object id;

  /// How one goes and the next comes.
  final EditorSwitchMotion motion;

  /// The controls of [id].
  final Widget child;

  /// How long what came takes no pointer, also where nothing moves. For
  /// controls that lie under the last ones and do something else: the rest of a
  /// burst of taps was not for them.
  final Duration calm;

  @override
  State<EditorSwitch> createState() => _EditorSwitchState();
}

class _EditorSwitchState extends State<EditorSwitch>
    with TickerProviderStateMixin {
  // How much of what is seen is there.
  late final AnimationController _there = AnimationController(
    vsync: this,
    value: 1,
  )..addStatusListener(_onStatus);
  // Its time is not for the eye: it is not shorter for who wants no motion.
  late final AnimationController _calms = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );
  late Object _seen = widget.id;
  // As it was last built while it was wanted.
  late Widget _child = widget.child;
  // Where it goes, or comes from; kept when it turns back.
  late EditorSwitchLeg _gone = widget.motion.leaving;

  @override
  void didUpdateWidget(EditorSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isLeaving = _there.status == AnimationStatus.reverse;
    if (widget.id == _seen) {
      _child = widget.child;
      if (isLeaving) _come();
    } else if (!isLeaving) {
      _leave();
    }
  }

  @override
  void dispose() {
    _there.dispose();
    _calms.dispose();
    super.dispose();
  }

  // A part of the way takes a part of the time.
  Duration _lengthOf(EditorSwitchLeg leg, double way) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : leg.duration * way;

  void _leave() {
    final leg = widget.motion.leaving;
    if (_there.isCompleted) _gone = leg;
    final length = _lengthOf(leg, _there.value);
    // Within a build: nothing may be told now.
    if (length == Duration.zero) return _change();
    unawaited(_there.animateBack(0, duration: length, curve: leg.curve));
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) setState(_change);
  }

  void _change() {
    if (widget.calm > Duration.zero) {
      _calms.duration = widget.calm;
      unawaited(_calms.forward(from: 0));
    }
    _seen = widget.id;
    _child = widget.child;
    _gone = widget.motion.arriving;
    if (_lengthOf(_gone, 1) == Duration.zero) {
      _there.value = 1;
    } else {
      _come(from: 0);
    }
  }

  void _come({double? from}) {
    final leg = widget.motion.arriving;
    if (from != null) _there.value = from;
    unawaited(
      _there.animateTo(
        1,
        duration: _lengthOf(leg, 1 - _there.value),
        curve: leg.curve,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_there, _calms]),
    child: KeyedSubtree(key: ValueKey(_seen), child: _child),
    builder: (context, child) {
      final there = _there.value;
      final isLeaving = _there.status == AnimationStatus.reverse;
      return IgnorePointer(
        ignoring: isLeaving || _calms.isAnimating,
        child: ExcludeFocus(
          excluding: isLeaving,
          child: ExcludeSemantics(
            excluding: isLeaving,
            child: Opacity(
              opacity: lerpDouble(_gone.opacity, 1, there)!.clamp(0, 1),
              child: Transform.translate(
                offset: Offset(0, _gone.shift * (1 - there)),
                child: Transform.scale(
                  scale: lerpDouble(_gone.scale, 1, there),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// How an [EditorSwitch] goes from one set of controls to the next: two
/// movements, one after the other.
@immutable
final class EditorSwitchMotion {
  /// Creates the motion.
  const EditorSwitchMotion({required this.leaving, required this.arriving});

  /// The one that is there goes.
  final EditorSwitchLeg leaving;

  /// The next one comes.
  final EditorSwitchLeg arriving;

  /// This motion with the given fields replaced.
  EditorSwitchMotion copyWith({
    EditorSwitchLeg? leaving,
    EditorSwitchLeg? arriving,
  }) => EditorSwitchMotion(
    leaving: leaving ?? this.leaving,
    arriving: arriving ?? this.arriving,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorSwitchMotion &&
      other.leaving == leaving &&
      other.arriving == arriving;

  @override
  int get hashCode => Object.hash(leaving, arriving);
}

/// One of the two movements of an [EditorSwitchMotion].
@immutable
final class EditorSwitchLeg {
  /// Creates the movement.
  const EditorSwitchLeg({
    required this.duration,
    this.curve = Curves.linear,
    this.shift = 0,
    this.scale = 1,
    this.opacity = 0,
  });

  /// How long it takes.
  final Duration duration;

  /// Of how much of it is done.
  final Curve curve;

  /// How far under their place the controls are when they are gone; over it
  /// when negative.
  final double shift;

  /// How large they are then, as a share of their size.
  final double scale;

  /// How much is seen of them then.
  final double opacity;

  /// This movement with the given fields replaced.
  EditorSwitchLeg copyWith({
    Duration? duration,
    Curve? curve,
    double? shift,
    double? scale,
    double? opacity,
  }) => EditorSwitchLeg(
    duration: duration ?? this.duration,
    curve: curve ?? this.curve,
    shift: shift ?? this.shift,
    scale: scale ?? this.scale,
    opacity: opacity ?? this.opacity,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorSwitchLeg &&
      other.duration == duration &&
      other.curve == curve &&
      other.shift == shift &&
      other.scale == scale &&
      other.opacity == opacity;

  @override
  int get hashCode => Object.hash(duration, curve, shift, scale, opacity);
}
