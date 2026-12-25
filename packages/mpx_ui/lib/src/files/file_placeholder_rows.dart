import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';

/// Lends the placeholder rows under it one light, so it crosses them all
/// together. It rests where the user wants no motion.
class FilePlaceholderLight extends StatefulWidget {
  /// Creates the light over the rows [builder] draws with it.
  const FilePlaceholderLight({
    required this.sweep,
    required this.builder,
    super.key,
  });

  /// How long it takes to cross.
  final Duration sweep;

  /// Draws the rows; the light runs from 0 to 1.
  final Widget Function(BuildContext context, Animation<double> light) builder;

  @override
  State<FilePlaceholderLight> createState() => _FilePlaceholderLightState();
}

class _FilePlaceholderLightState extends State<FilePlaceholderLight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: widget.sweep,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _light.value = 0;
    } else if (!_light.isAnimating) {
      _light.repeat();
    }
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _light);
}

/// A row that stands for a file still loading.
class FilePlaceholderRow extends StatelessWidget {
  /// Creates the row.
  const FilePlaceholderRow({
    required this.style,
    required this.tokens,
    required this.light,
    super.key,
  });

  /// The measures.
  final FilePlaceholderStyle style;

  /// The colours.
  final FileBrowserTokens tokens;

  /// The light of [FilePlaceholderLight].
  final Animation<double> light;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('mpx-file-placeholder'),
    height: style.rowHeight,
    child: CustomPaint(
      painter: _PlaceholderPainter(
        style: style,
        tokens: tokens,
        light: light,
        direction: Directionality.of(context),
      ),
    ),
  );
}

class _PlaceholderPainter extends CustomPainter {
  _PlaceholderPainter({
    required this.style,
    required this.tokens,
    required this.light,
    required this.direction,
  }) : super(repaint: light);

  final FilePlaceholderStyle style;
  final FileBrowserTokens tokens;
  final Animation<double> light;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final FilePlaceholderStyle(:lineStart, :lineHeight) = style;
    // From fully before the row to fully after it.
    final centre = size.width * (light.value * 3 - 1);
    final paint = Paint()
      ..shader =
          LinearGradient(
            colors: [
              tokens.placeholder,
              tokens.placeholderLight,
              tokens.placeholder,
            ],
          ).createShader(
            Rect.fromCenter(
              center: Offset(centre, 0),
              width: size.width,
              height: size.height,
            ),
          );
    if (direction == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    void bar(double start, double top, double width, double height, double r) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(start, top, width, height),
            Radius.circular(r),
          ),
          paint,
        );
    // A line never runs out of a narrow row.
    double within(double width) =>
        width.clamp(0, (size.width - lineStart * 2 + style.tileStart).abs());
    bar(
      style.tileStart,
      style.tileTop,
      style.tileExtent,
      style.tileExtent,
      style.tileRadius,
    );
    bar(
      lineStart,
      style.nameTop,
      within(style.nameWidth),
      lineHeight,
      lineHeight / 2,
    );
    bar(
      lineStart,
      style.subtitleTop,
      within(style.subtitleWidth),
      lineHeight,
      lineHeight / 2,
    );
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) =>
      old.style != style || old.tokens != tokens || old.direction != direction;
}
