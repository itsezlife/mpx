import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// Builds a sign that moves: in [color], [size] high and wide, on a button
/// that is [isOn] or not and has a pointer over it or not.
typedef EditorGlyphBuilder =
    Widget Function(
      BuildContext context, {
      required Color color,
      required double size,
      required bool isOn,
      required bool isHovered,
    });

/// A sign on a button, drawn in one colour.
@immutable
sealed class EditorGlyph {
  const EditorGlyph();

  /// A glyph of an icon font.
  const factory EditorGlyph.icon(IconData icon) = EditorGlyph$Icon;

  /// One path on a square of 24 by 24, filled, or drawn as a line of
  /// [strokeWidth] with round ends.
  ///
  /// It is one path on purpose: its parts are painted once, so where they
  /// meet nothing gets thicker or, in a colour that is seen through, darker.
  const factory EditorGlyph.path(
    ValueGetter<Path> build, {
    double? strokeWidth,
  }) = EditorGlyph$Path;

  /// [still], which plays once for a pointer that comes over its button, and is
  /// back as it was when that leaves. It swings by [turn], a share of a whole
  /// turn, to both sides, and goes by [shift] on its square of 24 and grows by
  /// [grow] on the way there and back.
  const factory EditorGlyph.playing(
    EditorGlyph still, {
    double turn,
    Offset shift,
    double grow,
    Duration length,
  }) = EditorGlyph$Playing;

  /// [outline], over which [filled] opens in a circle from the middle, up to
  /// [radius] on their square of 24, once it [isFilled], and closes again.
  const factory EditorGlyph.filling(
    EditorGlyph outline,
    EditorGlyph filled, {
    required bool isFilled,
    double radius,
    Duration length,
  }) = EditorGlyph$Filling;

  /// One path that has several places to be [at], as [EditorGlyph.path] is
  /// one. A sign that is given another place goes there in [length], from
  /// where it is.
  const factory EditorGlyph.between(
    Path Function(double at) build, {
    required double at,
    double? strokeWidth,
    Duration length,
  }) = EditorGlyph$Between;

  /// What [build] makes: a sign that moves under a pointer or when its button
  /// is turned on.
  const factory EditorGlyph.animated(EditorGlyphBuilder build) =
      EditorGlyph$Animated;
}

/// See [EditorGlyph.icon].
final class EditorGlyph$Icon extends EditorGlyph {
  /// Creates the glyph.
  const EditorGlyph$Icon(this.icon);

  /// The icon.
  final IconData icon;

  @override
  bool operator ==(Object other) =>
      other is EditorGlyph$Icon && other.icon == icon;

  @override
  int get hashCode => icon.hashCode;
}

/// See [EditorGlyph.path].
final class EditorGlyph$Path extends EditorGlyph {
  /// Creates the glyph.
  const EditorGlyph$Path(this.build, {this.strokeWidth});

  /// The square a path is drawn on.
  static const double side = 24;

  /// Builds the path; a static function, so that glyphs can be compared.
  final ValueGetter<Path> build;

  /// The width of the line; null for a filled path.
  final double? strokeWidth;

  @override
  bool operator ==(Object other) =>
      other is EditorGlyph$Path &&
      other.build == build &&
      other.strokeWidth == strokeWidth;

  @override
  int get hashCode => Object.hash(build, strokeWidth);
}

/// See [EditorGlyph.animated].
final class EditorGlyph$Animated extends EditorGlyph {
  /// Creates the glyph.
  const EditorGlyph$Animated(this.build);

  /// Builds the sign; a static function, so that glyphs can be compared.
  final EditorGlyphBuilder build;

  @override
  bool operator ==(Object other) =>
      other is EditorGlyph$Animated && other.build == build;

  @override
  int get hashCode => build.hashCode;
}

/// See [EditorGlyph.filling].
final class EditorGlyph$Filling extends EditorGlyph {
  /// Creates the glyph.
  const EditorGlyph$Filling(
    this.outline,
    this.filled, {
    required this.isFilled,
    this.radius = 13,
    this.length = const Duration(milliseconds: 160),
  });

  /// The sign while it is empty.
  final EditorGlyph outline;

  /// The sign once it is full.
  final EditorGlyph filled;

  /// Which of them it is, or is on the way to.
  final bool isFilled;

  /// How far the circle opens, on a square of [EditorGlyph$Path.side].
  final double radius;

  /// How long it takes.
  final Duration length;

  @override
  bool operator ==(Object other) =>
      other is EditorGlyph$Filling &&
      other.outline == outline &&
      other.filled == filled &&
      other.isFilled == isFilled &&
      other.radius == radius &&
      other.length == length;

  @override
  int get hashCode => Object.hash(outline, filled, isFilled, radius, length);
}

/// See [EditorGlyph.between].
final class EditorGlyph$Between extends EditorGlyph {
  /// Creates the glyph.
  const EditorGlyph$Between(
    this.build, {
    required this.at,
    this.strokeWidth,
    this.length = const Duration(milliseconds: 330),
  });

  /// Builds the path at a place; a static function, so that glyphs can be
  /// compared.
  final Path Function(double at) build;

  /// Where it is, or is on the way to.
  final double at;

  /// The width of the line; null for a filled path.
  final double? strokeWidth;

  /// How long it takes to another place.
  final Duration length;

  @override
  bool operator ==(Object other) =>
      other is EditorGlyph$Between &&
      other.build == build &&
      other.at == at &&
      other.strokeWidth == strokeWidth &&
      other.length == length;

  @override
  int get hashCode => Object.hash(build, at, strokeWidth, length);
}

/// See [EditorGlyph.playing].
final class EditorGlyph$Playing extends EditorGlyph {
  /// Creates the glyph.
  const EditorGlyph$Playing(
    this.still, {
    this.turn = 0,
    this.shift = Offset.zero,
    this.grow = 0,
    this.length = const Duration(milliseconds: 350),
  });

  /// The sign.
  final EditorGlyph still;

  /// How far it swings, as a share of a whole turn.
  final double turn;

  /// How far it goes, on a square of [EditorGlyph$Path.side].
  final Offset shift;

  /// How much larger it gets, as a share of its size.
  final double grow;

  /// How long it plays.
  final Duration length;

  @override
  bool operator ==(Object other) =>
      other is EditorGlyph$Playing &&
      other.still == still &&
      other.turn == turn &&
      other.shift == shift &&
      other.grow == grow &&
      other.length == length;

  @override
  int get hashCode => Object.hash(still, turn, shift, grow, length);
}

/// Shows a [glyph]. Screen readers hear nothing of it: the button around it
/// has the word. On an [EditorPress] it follows the pointer as the
/// [EditorPressTokens] say.
class EditorGlyphView extends StatelessWidget {
  /// Creates the view.
  const EditorGlyphView(
    this.glyph, {
    required this.color,
    this.size = 24,
    this.isOn = false,
    this.dims = true,
    super.key,
  });

  /// What it shows.
  final EditorGlyph glyph;

  /// Its colour.
  final Color color;

  /// Its height and width, whatever the user's text size is.
  final double size;

  /// Whether what the button is for is on.
  final bool isOn;

  /// Whether it is dimmed on a button that can do nothing; not where the whole
  /// button is.
  final bool dims;

  /// [color] as something on the [EditorPress] around [context] has it now.
  static Color colorOf(
    BuildContext context,
    Color color, {
    bool isOn = false,
    bool dims = true,
  }) => switch (EditorPress.stateOf(context)) {
    null => color,
    (isEnabled: false, isHovered: _) when !dims => color,
    (:final isEnabled, :final isHovered) => EditorPressScope.of(
      context,
    ).signOf(color, isOn: isOn, isEnabled: isEnabled, isHovered: isHovered),
  };

  @override
  Widget build(BuildContext context) {
    final color = colorOf(context, this.color, isOn: isOn, dims: dims);
    final isStill = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    EditorGlyphView part(EditorGlyph glyph) => EditorGlyphView(
      glyph,
      color: this.color,
      size: size,
      isOn: isOn,
      dims: dims,
    );
    return switch (glyph) {
      EditorGlyph$Icon(:final icon) => ExcludeSemantics(
        child: Icon(icon, size: size, color: color, applyTextScaling: false),
      ),
      final EditorGlyph$Path glyph => CustomPaint(
        size: Size.square(size),
        painter: _GlyphPainter(
          glyph.build,
          color,
          strokeWidth: glyph.strokeWidth,
        ),
      ),
      final EditorGlyph$Playing glyph => _Playing(
        glyph: glyph,
        isHovered: EditorPress.stateOf(context)?.isHovered ?? false,
        size: size,
        child: part(glyph.still),
      ),
      EditorGlyph$Filling(
        :final outline,
        :final filled,
        :final isFilled,
        :final radius,
        :final length,
      ) =>
        TweenAnimationBuilder<double>(
          tween: Tween(end: isFilled ? 1 : 0),
          duration: isStill ? Duration.zero : length,
          builder: (context, share, _) => switch (share) {
            0 => part(outline),
            1 => part(filled),
            _ => Stack(
              children: [
                part(outline),
                ClipPath(
                  clipper: _FromMiddle(
                    radius * share * size / EditorGlyph$Path.side,
                  ),
                  child: part(filled),
                ),
              ],
            ),
          },
        ),
      EditorGlyph$Between(
        :final build,
        :final at,
        :final strokeWidth,
        :final length,
      ) =>
        TweenAnimationBuilder<double>(
          tween: Tween(end: at),
          duration: isStill ? Duration.zero : length,
          curve: Curves.easeInOut,
          builder: (context, at, _) => CustomPaint(
            size: Size.square(size),
            painter: _GlyphPainter(
              () => build(at),
              color,
              strokeWidth: strokeWidth,
              part: (build, at),
            ),
          ),
        ),
      EditorGlyph$Animated(:final build) => ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: build(
            context,
            color: color,
            size: size,
            isOn: isOn,
            isHovered: EditorPress.stateOf(context)?.isHovered ?? false,
          ),
        ),
      ),
    };
  }
}

class _FromMiddle extends CustomClipper<Path> {
  const _FromMiddle(this.radius);

  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..addOval(
      Rect.fromCircle(center: size.center(Offset.zero), radius: radius),
    );

  @override
  bool shouldReclip(_FromMiddle oldClipper) => oldClipper.radius != radius;
}

/// Moves a whole sign, so that it stays the one path or icon it is.
class _Playing extends StatefulWidget {
  const _Playing({
    required this.glyph,
    required this.isHovered,
    required this.size,
    required this.child,
  });

  final EditorGlyph$Playing glyph;
  final bool isHovered;
  final double size;
  final Widget child;

  @override
  State<_Playing> createState() => _PlayingState();
}

class _PlayingState extends State<_Playing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _played;

  @override
  void initState() {
    super.initState();
    _played = AnimationController(vsync: this);
  }

  @override
  void didUpdateWidget(_Playing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isHovered == widget.isHovered) return;
    if (!widget.isHovered || MediaQuery.disableAnimationsOf(context)) {
      _played.value = 0;
      return;
    }
    _played.duration = widget.glyph.length;
    unawaited(_played.forward(from: 0));
  }

  @override
  void dispose() {
    _played.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _played,
    child: widget.child,
    builder: (context, child) {
      final _Playing(:glyph, :size) = widget;
      final swing = math.sin(2 * math.pi * _played.value);
      final there = math.sin(math.pi * _played.value);
      final shift = glyph.shift * (there * size / EditorGlyph$Path.side);
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..translateByDouble(shift.dx, shift.dy, 0, 1)
          ..rotateZ(2 * math.pi * glyph.turn * swing)
          ..scaleByDouble(1 + glyph.grow * there, 1 + glyph.grow * there, 1, 1),
        child: child,
      );
    },
  );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(
    this.build,
    this.color, {
    required this.strokeWidth,
    this.part,
  });

  final ValueGetter<Path> build;
  final Color color;
  final double? strokeWidth;
  // What [build] is known by where it is made anew each time.
  final Object? part;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (strokeWidth case final width?) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }
    canvas
      ..scale(size.width / EditorGlyph$Path.side)
      ..drawPath(build(), paint);
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      (oldDelegate.part ?? oldDelegate.build) != (part ?? build) ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.color != color;
}
