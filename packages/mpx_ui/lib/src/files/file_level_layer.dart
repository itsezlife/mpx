import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_level_transition.dart';

/// The part a level has in a level change.
enum FileLevelPart {
  /// It is entered, or left on the way back: the one on top.
  over,

  /// It is covered, or uncovered on the way back.
  under,

  /// No level change runs.
  alone,
}

/// Draws one level of a level change where the transition has it.
///
/// It wraps the level the same way in every [part], so the level keeps its
/// state as a change begins and ends.
class FileLevelLayer extends StatelessWidget {
  /// Creates the layer.
  const FileLevelLayer({
    required this.transition,
    required this.part,
    required this.motion,
    required this.forward,
    required this.background,
    required this.child,
    super.key,
  });

  /// How levels change.
  final FileLevelTransition transition;

  /// This level's part.
  final FileLevelPart part;

  /// The change's progress, from 0 to 1, before the transition's curve.
  final Animation<double> motion;

  /// Whether the change goes into a level.
  final bool forward;

  /// Behind a level that slides over another.
  final Color background;

  /// The level.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final toEnd = Directionality.of(context) == TextDirection.ltr ? 1.0 : -1.0;
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: motion,
        child: child,
        builder: (context, child) {
          final (:dx, :scale, :opacity, :dim, :fill) = _drawn(
            constraints.maxWidth,
          );
          return Transform(
            transform: Matrix4.translationValues(dx * toEnd, 0, 0)
              ..scaleByDouble(scale, scale, 1, 1),
            alignment: Alignment.center,
            child: Opacity(
              opacity: opacity,
              child: DecoratedBox(
                decoration: BoxDecoration(color: fill),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    color: Color.fromRGBO(0, 0, 0, dim),
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  ({double dx, double scale, double opacity, double dim, Color? fill}) _drawn(
    double width,
  ) {
    final moved = transition.curve.transform(motion.value);
    // How far the level on top covers the other one.
    final covered = forward ? moved : 1 - moved;
    return switch ((transition, part)) {
      (_, FileLevelPart.alone) => (
        dx: 0,
        scale: 1,
        opacity: 1,
        dim: 0,
        fill: null,
      ),
      (FileLevelTransition$SlideFade(:final shift), FileLevelPart.over) => (
        dx: shift * (1 - covered),
        scale: 1,
        opacity: covered.clamp(0, 1),
        dim: 0,
        fill: null,
      ),
      (
        FileLevelTransition$SlideFade(:final coveredScale),
        FileLevelPart.under,
      ) =>
        (
          dx: 0,
          scale: 1 - (1 - coveredScale) * covered,
          opacity: (1 - covered).clamp(0, 1),
          dim: 0,
          fill: null,
        ),
      (FileLevelTransition$Push(), FileLevelPart.over) => (
        dx: width * (1 - covered),
        scale: 1,
        opacity: 1,
        dim: 0,
        fill: background,
      ),
      (
        FileLevelTransition$Push(:final coveredShift, :final coveredDim),
        FileLevelPart.under,
      ) =>
        (
          dx: -width * coveredShift * covered,
          scale: 1,
          opacity: 1,
          dim: (coveredDim * covered).clamp(0, 1),
          fill: null,
        ),
    };
  }
}
