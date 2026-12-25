import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/render/canvas/canvas_marks.dart';

/// The frame and the two handles of the selected entity, and the lines it
/// snapped to, for `EditCanvas.overlay`. It takes no pointers.
///
/// The frame comes and goes with the selection, and makes room while two
/// fingers hold the entity, for then they cover its handles. Around a sticker
/// or an emoji it is round, where the look says so.
class EntityMarks extends StatefulWidget {
  /// Shows the marks of [controller].
  const EntityMarks({
    required this.controller,
    this.tokens = const CanvasMarkTokens(),
    super.key,
  });

  /// The entities.
  final EntitiesController controller;

  /// The look.
  final CanvasMarkTokens tokens;

  @override
  State<EntityMarks> createState() => _EntityMarksState();
}

class _EntityMarksState extends State<EntityMarks>
    with TickerProviderStateMixin {
  late final AnimationController _comes = AnimationController(vsync: this);
  late final AnimationController _yields = AnimationController(vsync: this);
  bool _isStill = false;
  // The last one there was: the frame is seen going after its entity.
  _Frame? _frame;

  @override
  void initState() {
    super.initState();
    _listen(widget.controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _isStill = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _follow();
  }

  @override
  void didUpdateWidget(EntityMarks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    _unlisten(oldWidget.controller);
    _listen(widget.controller);
    _frame = null;
    _follow();
  }

  @override
  void dispose() {
    _unlisten(widget.controller);
    _comes.dispose();
    _yields.dispose();
    super.dispose();
  }

  void _listen(EntitiesController entities) => entities
    ..scene.addListener(_follow)
    ..addListener(_follow);

  void _unlisten(EntitiesController entities) => entities
    ..scene.removeListener(_follow)
    ..removeListener(_follow);

  void _follow() {
    final entities = widget.controller;
    final box = entities.scene.value?.selection;
    final id = entities.value.selected;
    final isThere =
        box != null &&
        id != null &&
        switch (entities.value.phase) {
          EntitiesPhase$Editing() => widget.tokens.framesTyping,
          _ => true,
        };
    if (isThere) {
      // Another entity's frame does not move over from the last one's.
      if (id != _frame?.id) _comes.value = 0;
      _frame = _Frame(
        id,
        box,
        isRound: widget.tokens.frameRounds && _isRound(entities.selected, box),
      );
    }
    _run(_comes, widget.tokens.comes, isOn: isThere);
    _run(
      _yields,
      widget.tokens.yields,
      isOn:
          entities.value.phase == const EntitiesPhase$Moving(EntityGrip.pinch),
    );
  }

  // A round frame has its handles where the engine has them only around what
  // is about as high as it is wide.
  static bool _isRound(EditEntity? entity, EntityBox box) =>
      entity is EditEntity$Host &&
      entity.hint != HostContentHint.image &&
      (box.size.width - box.size.height).abs() < box.size.longestSide / 10;

  void _run(
    AnimationController motion,
    Duration duration, {
    required bool isOn,
  }) {
    if (motion.status.isForwardOrCompleted == isOn) return;
    // From where it is, so that a tap on the way does not make it jump.
    (isOn ? motion.animateTo : motion.animateBack)(
      isOn ? 1 : 0,
      duration: _isStill ? Duration.zero : duration,
      curve: widget.tokens.curve,
    );
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(size: Size.infinite, painter: _EntityPainter(this)),
  );
}

@immutable
final class _Frame {
  const _Frame(this.id, this.box, {required this.isRound});

  final EntityId id;
  final EntityBox box;
  final bool isRound;
}

class _EntityPainter extends CustomPainter {
  _EntityPainter(this.state)
    : tokens = state.widget.tokens,
      entities = state.widget.controller,
      super(
        repaint: Listenable.merge([
          state.widget.controller.scene,
          state._comes,
          state._yields,
        ]),
      );

  final _EntityMarksState state;
  final CanvasMarkTokens tokens;
  final EntitiesController entities;

  @override
  void paint(Canvas canvas, Size size) {
    for (final EntityGuideLine(:from, :to, :opacity)
        in entities.scene.value?.guides ?? const <EntityGuideLine>[]) {
      CanvasMarks.guide(canvas, from, to, tokens, opacity: opacity);
    }
    final frame = state._frame;
    final share = state._comes.value;
    final opacity = share * (1 - state._yields.value);
    if (frame == null || opacity <= 0) return;

    final box = frame.box;
    final scale = tokens.scaleFrom + (1 - tokens.scaleFrom) * share;
    canvas
      ..save()
      ..translate(box.center.dx, box.center.dy)
      ..rotate(box.degrees * math.pi / 180)
      ..scale(scale);
    final place = box.frame.shift(-box.center);
    CanvasMarks.stroke(
      canvas,
      _line(place, isRound: frame.isRound),
      tokens,
      width: tokens.frameWidth,
      cap: tokens.frameCap,
      opacity: opacity,
    );
    for (final side in [place.centerLeft, place.centerRight]) {
      CanvasMarks.handle(
        canvas,
        side,
        tokens,
        fill: tokens.grip,
        radius: tokens.gripRadius,
        edge: tokens.gripEdge,
        opacity: opacity,
      );
    }
    canvas.restore();
  }

  Path _line(Rect place, {required bool isRound}) {
    final radius = math.min(tokens.frameRadius, place.shortestSide / 2);
    return CanvasMarks.dashed(
      isRound
          ? (Path()..addOval(
              Rect.fromCircle(center: Offset.zero, radius: place.width / 2),
            ))
          : (Path()..addRRect(
              RRect.fromRectAndRadius(place, Radius.circular(radius)),
            )),
      tokens.frameDash,
      gap: tokens.frameGap,
    );
  }

  @override
  bool shouldRepaint(_EntityPainter oldDelegate) =>
      oldDelegate.entities != entities || oldDelegate.tokens != tokens;
}
