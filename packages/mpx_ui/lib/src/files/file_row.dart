import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_ui/src/files/file_badge.dart';
import 'package:mpx_ui/src/files/file_row_style.dart';
import 'package:mpx_ui/src/text/middle_elided_text.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// One file as a row: its [FileBadge], its name on one line cut in the
/// middle, a subtitle, a trailing slot, and a check over the badge's corner
/// while it is selected.
///
/// The file browser's list draws its files with it; public so a host's own
/// surface (a confirmation of picked files) draws the same row. It holds no
/// rule: what a tap does, and whether a second one counts, is its owner's.
///
/// ## Disabled
///
/// A row that is not [enabled] is drawn dimmed and says so to a screen
/// reader, but its taps still reach [onTap]: a file that may not be picked
/// is refused with a reason, which only its owner knows. A row that is to
/// ignore taps gets no [onTap].
///
/// ## Trailing slot
///
/// [trailing] stands centred at the row's end and takes its own taps (a
/// remove button).
class FileRow extends StatefulWidget {
  /// A row of the file [name].
  const FileRow({
    required this.name,
    required this.style,
    this.subtitle,
    this.thumbnail,
    this.selected = false,
    this.enabled = true,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.tokens = const FileRowTokens(),
    super.key,
  });

  /// The file's name, with its extension.
  final String name;

  /// The line under the name (a size, a size and a date), or null for none.
  final String? subtitle;

  /// The picture of the file, for the badge; null for none.
  final MediaKey? thumbnail;

  /// Whether the check shows.
  final bool selected;

  /// Whether the file may be picked; see the class.
  final bool enabled;

  /// A widget at the row's end, or null for none.
  final Widget? trailing;

  /// Called by a tap; null for a row that is no button.
  final VoidCallback? onTap;

  /// Called by a long press.
  final VoidCallback? onLongPress;

  /// Measures and type.
  final FileRowStyle style;

  /// Colours.
  final FileRowTokens tokens;

  @override
  State<FileRow> createState() => _FileRowState();
}

class _FileRowState extends State<FileRow> with SingleTickerProviderStateMixin {
  late final AnimationController _press;

  @override
  void initState() {
    super.initState();
    _press = AnimationController(vsync: this, duration: widget.style.pressFade);
  }

  @override
  void didUpdateWidget(FileRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _press.duration = widget.style.pressFade;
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
    final FileRow(
      :name,
      :subtitle,
      :selected,
      :enabled,
      :trailing,
      :onTap,
      :onLongPress,
      :style,
      :tokens,
    ) = widget;
    final pressable = onTap != null || onLongPress != null;
    Widget row = Stack(
      children: [
        Positioned.fill(
          child: FadeTransition(
            key: const ValueKey('mpx-file-press'),
            opacity: _press,
            child: ColoredBox(color: tokens.pressed),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: style.height),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: style.textStart),
              Expanded(child: _texts()),
              SizedBox(width: style.endInset),
              if (trailing != null) ...[
                _centred(trailing),
                SizedBox(width: style.endInset),
              ],
            ],
          ),
        ),
        PositionedDirectional(
          start: style.badgeStart,
          top: style.badgeTop,
          child: FileBadge(
            name: name,
            extent: style.badgeExtent,
            thumbnail: widget.thumbnail,
            radius: style.badgeRadius,
            labelStyle: style.extensionStyle,
            tokens: tokens,
          ),
        ),
        PositionedDirectional(
          start: style.checkStart,
          top: style.checkTop,
          child: _Check(selected: selected, style: style, tokens: tokens),
        ),
      ],
    );
    if (pressable) {
      row = GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: (_) => _down(),
        onTapUp: (_) => _up(),
        onTapCancel: _up,
        onTap: onTap,
        onLongPress: onLongPress,
        child: row,
      );
    }
    return Semantics(
      container: true,
      // A control in the trailing slot stays a node of its own.
      explicitChildNodes: true,
      label: [name, ?subtitle].join(', '),
      button: pressable ? true : null,
      enabled: pressable || !enabled ? enabled : null,
      selected: pressable || selected ? selected : null,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Opacity(
        opacity: enabled ? 1 : style.disabledOpacity,
        child: MpxTextRoot.wrap(context, row),
      ),
    );
  }

  // Centred in the row's own height, not in one a larger text scale grew.
  Widget _centred(Widget child) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: widget.style.height),
    child: Center(widthFactor: 1, heightFactor: 1, child: child),
  );

  Widget _texts() {
    final FileRow(:name, :subtitle, :style, :tokens) = widget;
    final title = MiddleElidedText(
      name,
      style: style.nameStyle.copyWith(color: tokens.name),
    );
    return ExcludeSemantics(
      child: subtitle == null
          ? _centred(SizedBox(width: double.infinity, child: title))
          : Padding(
              padding: EdgeInsets.only(
                top: style.textTop,
                bottom: style.textGap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  SizedBox(height: style.textGap),
                  Text(
                    subtitle,
                    style: style.subtitleStyle.copyWith(color: tokens.subtitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
    );
  }
}

/// The check over the badge's corner; nothing at all while unselected.
class _Check extends StatelessWidget {
  const _Check({
    required this.selected,
    required this.style,
    required this.tokens,
  });

  final bool selected;
  final FileRowStyle style;
  final FileRowTokens tokens;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    // No start value: a row built selected shows its check at once.
    tween: Tween(end: selected ? 1 : 0),
    duration: style.checkDuration,
    curve: Curves.easeOut,
    builder: (context, scale, child) => scale == 0
        ? const SizedBox.shrink()
        : Transform.scale(scale: scale, child: child),
    child: CustomPaint(
      key: const ValueKey('mpx-file-check'),
      size: Size.square(style.checkFrame),
      painter: _CheckPainter(
        extent: style.checkExtent,
        fill: tokens.checkFill,
        ring: tokens.checkRing,
        mark: tokens.checkMark,
      ),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter({
    required this.extent,
    required this.fill,
    required this.ring,
    required this.mark,
  });

  final double extent;
  final Color fill;
  final Color ring;
  final Color mark;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final tick = Path()
      ..moveTo(centre.dx - extent * 0.22, centre.dy)
      ..lineTo(centre.dx - extent * 0.06, centre.dy + extent * 0.16)
      ..lineTo(centre.dx + extent * 0.22, centre.dy - extent * 0.14);
    canvas
      ..drawCircle(centre, size.shortestSide / 2, Paint()..color = ring)
      ..drawCircle(centre, extent / 2, Paint()..color = fill)
      ..drawPath(
        tick,
        Paint()
          ..color = mark
          ..style = PaintingStyle.stroke
          ..strokeWidth = extent * 0.09
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.extent != extent ||
      old.fill != fill ||
      old.ring != ring ||
      old.mark != mark;
}
