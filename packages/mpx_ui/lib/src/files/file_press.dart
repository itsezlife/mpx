import 'package:flutter/widgets.dart';

/// Builds the press feedback of a file browser's control, for a host that
/// has an ink of its own: a widget that draws [FilePress.child], calls
/// [FilePress.onTap] and [FilePress.onLongPress], and shows the press.
///
/// The control names itself to assistive technology around what the builder
/// returns, so the builder adds no semantics.
typedef FilePressBuilder =
    Widget Function(BuildContext context, FilePress press);

/// A control of the file browser (a row, a header button) as its
/// [FilePressBuilder] gets it.
@immutable
final class FilePress {
  /// Describes a control.
  const FilePress({
    required this.child,
    required this.color,
    this.radius = BorderRadius.zero,
    this.fade = const Duration(milliseconds: 200),
    this.onTap,
    this.onLongPress,
  });

  /// What a tap does; null for nothing.
  final VoidCallback? onTap;

  /// What a long press does; null for nothing.
  final VoidCallback? onLongPress;

  /// The control's shape, to clip the feedback to.
  final BorderRadius radius;

  /// The tokens' colour over a pressed control.
  final Color color;

  /// How long the stock highlight takes to fade.
  final Duration fade;

  /// What the control draws. It keeps its size.
  final Widget child;

  /// The stock feedback: [color] over the control while the finger is down,
  /// faded after.
  static Widget highlight(BuildContext context, FilePress press) =>
      _PressHighlight(press);
}

class _PressHighlight extends StatefulWidget {
  const _PressHighlight(this.press);

  final FilePress press;

  @override
  State<_PressHighlight> createState() => _PressHighlightState();
}

class _PressHighlightState extends State<_PressHighlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: widget.press.fade,
  );

  @override
  void didUpdateWidget(_PressHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    _press.duration = widget.press.fade;
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  // Lit at once and faded after: a quick tap goes down and up within one
  // frame, and a highlight that faded in would never show for it.
  void _down() => _press.value = 1;

  void _up() => _press.reverse();

  @override
  Widget build(BuildContext context) {
    final FilePress(:onTap, :onLongPress, :radius, :color, :child) =
        widget.press;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapDown: (_) => _down(),
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              key: const ValueKey('mpx-file-press'),
              opacity: _press,
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, borderRadius: radius),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
