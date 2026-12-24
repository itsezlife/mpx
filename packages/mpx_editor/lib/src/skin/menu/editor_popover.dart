import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Where a popover opens from its anchor.
enum EditorPopoverSide {
  /// Above it, over its middle; under it where there is more room.
  above,

  /// Down and forward from its corner, turned where there is no room: a menu
  /// at the pointer.
  corner,
}

/// The look and the motion of the menus and the other popovers.
@immutable
final class EditorPopoverTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorPopoverTokens({
    this.fill = const Color(0xFF282829),
    this.foreground = const Color(0xFFFFFFFF),
    this.dimmed = const Color(0x99FFFFFF),
    this.shadow = const Color(0x55000000),
    this.radius = 8,
    this.margin = 8,
    this.gap = 8,
    this.maxWidth = 280,
    this.word = const TextStyle(fontSize: 14, height: 1.3),
    this.entry = const TextStyle(fontSize: 16, height: 1.3),
    this.comes = const Duration(milliseconds: 150),
    this.comesPerEntry = const Duration(milliseconds: 16),
    this.goes = const Duration(milliseconds: 150),
    this.shift = 6,
  });

  /// Behind the content.
  final Color fill;

  /// The words and the glyphs.
  final Color foreground;

  /// What is less important: the way on and back.
  final Color dimmed;

  /// Around it, on a light picture and a dark one.
  final Color shadow;

  /// The radius of the corners.
  final double radius;

  /// Kept free at the edges of the surface.
  final double margin;

  /// Between it and its anchor.
  final double gap;

  /// The widest a column gets.
  final double maxWidth;

  /// The entries of a row.
  final TextStyle word;

  /// The entries of a column.
  final TextStyle entry;

  /// How long it takes to come.
  final Duration comes;

  /// And how much longer for every entry it has.
  final Duration comesPerEntry;

  /// How long it takes to go.
  final Duration goes;

  /// How far an entry moves as it comes.
  final double shift;
}

/// Something small over the surface, beside what it belongs to: a menu, the
/// colours. It keeps itself inside of [padding], and grows out of its anchor.
///
/// It lies in a region as large as the surface, whose coordinates [anchor] is
/// in, and takes no pointer beside itself.
class EditorPopover extends StatefulWidget {
  /// Shows what [builder] builds beside [anchor].
  const EditorPopover({
    required this.anchor,
    required this.label,
    required this.builder,
    this.side = EditorPopoverSide.above,
    this.tokens = const EditorPopoverTokens(),
    this.padding = EdgeInsets.zero,
    this.maxWidth = double.infinity,
    this.entries = 1,
    this.isOpen = true,
    this.onOutdated,
    super.key,
  });

  /// What it belongs to.
  final Rect anchor;

  /// What screen readers call it.
  final String label;

  /// Builds the content, which comes as its share says: 1 when it is there.
  final Widget Function(BuildContext context, Animation<double> share) builder;

  /// Where it opens.
  final EditorPopoverSide side;

  /// The look.
  final EditorPopoverTokens tokens;

  /// What the edges of the surface take: bars, a notch, the keyboard.
  final EdgeInsets padding;

  /// The widest it gets.
  final double maxWidth;

  /// How many entries come one after the other.
  final int entries;

  /// Whether it is there; closed, it goes and is not touched meanwhile.
  final bool isOpen;

  /// Called when the surface got another size and [anchor] is no longer where
  /// it was, for a popover whose anchor does not follow.
  final VoidCallback? onOutdated;

  @override
  State<EditorPopover> createState() => _EditorPopoverState();
}

class _EditorPopoverState extends State<EditorPopover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _share = AnimationController(vsync: this);
  late final CurvedAnimation _eased = CurvedAnimation(
    parent: _share,
    curve: Curves.easeOut,
  );
  Size? _surface;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(EditorPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _run();
  }

  @override
  void dispose() {
    _eased.dispose();
    _share.dispose();
    super.dispose();
  }

  void _run() {
    final EditorPopover(:tokens, :entries, :isOpen) = widget;
    if (_share.status.isForwardOrCompleted == isOpen) return;
    final isStill = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _share
      ..duration = isStill
          ? Duration.zero
          : tokens.comes + tokens.comesPerEntry * entries
      ..reverseDuration = isStill ? Duration.zero : tokens.goes
      ..toggle();
  }

  void _measure(Size surface) {
    final before = _surface;
    _surface = surface;
    if (before == null || before == surface || widget.onOutdated == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onOutdated?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final EditorPopover(:tokens) = widget;
    final isOnTop = widget.side == EditorPopoverSide.above;
    return LayoutBuilder(
      builder: (context, constraints) {
        _measure(constraints.biggest);
        return IgnorePointer(
          ignoring: !widget.isOpen,
          child: ExcludeSemantics(
            excluding: !widget.isOpen,
            child: CustomSingleChildLayout(
              delegate: _Place(
                anchor: widget.anchor,
                side: widget.side,
                free: widget.padding + EdgeInsets.all(tokens.margin),
                gap: tokens.gap,
                maxWidth: widget.maxWidth,
                direction: Directionality.of(context),
              ),
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: widget.label,
                child: _Fading(
                  share: _share,
                  isOpen: widget.isOpen,
                  child: CustomPaint(
                    painter: _PlatePainter(_eased, tokens, growsUp: isOnTop),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.radius),
                      child: widget.builder(
                        context,
                        widget.isOpen ? _share : kAlwaysCompleteAnimation,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Coming, only the plate grows; going, all of it fades at once.
class _Fading extends StatelessWidget {
  const _Fading({
    required this.share,
    required this.isOpen,
    required this.child,
  });

  final Animation<double> share;
  final bool isOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: isOpen
        ? CurveTween(curve: const Interval(0, 0.4)).animate(share)
        : share,
    child: child,
  );
}

class _PlatePainter extends CustomPainter {
  _PlatePainter(this.share, this.tokens, {required this.growsUp})
    : super(repaint: share);

  final Animation<double> share;
  final EditorPopoverTokens tokens;
  final bool growsUp;

  @override
  void paint(Canvas canvas, Size size) {
    final least = math.min(size.height, 2 * tokens.radius);
    final height = least + (size.height - least) * share.value;
    final plate = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, growsUp ? size.height - height : 0, size.width, height),
      Radius.circular(tokens.radius),
    );
    canvas
      ..drawRRect(
        plate.shift(const Offset(0, 1)),
        Paint()
          ..color = tokens.shadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      ..drawRRect(plate, Paint()..color = tokens.fill);
  }

  @override
  bool shouldRepaint(_PlatePainter oldDelegate) =>
      oldDelegate.share != share ||
      oldDelegate.tokens != tokens ||
      oldDelegate.growsUp != growsUp;
}

class _Place extends SingleChildLayoutDelegate {
  const _Place({
    required this.anchor,
    required this.side,
    required this.free,
    required this.gap,
    required this.maxWidth,
    required this.direction,
  });

  // Less than this beside the anchor is no room: it lies over it then.
  static const double _least = 96;

  final Rect anchor;
  final EditorPopoverSide side;
  final EdgeInsets free;
  final double gap;
  final double maxWidth;
  final TextDirection direction;

  Rect _roomIn(Size size) {
    final all = free.deflateRect(Offset.zero & size);
    return Rect.fromLTWH(
      all.left,
      all.top,
      math.max(0, all.width),
      math.max(0, all.height),
    );
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final room = _roomIn(constraints.biggest);
    final beside = math.max(
      anchor.top - gap - room.top,
      room.bottom - anchor.bottom - gap,
    );
    return BoxConstraints(
      maxWidth: math.min(maxWidth, room.width),
      maxHeight: side == EditorPopoverSide.above && beside >= _least
          ? math.min(beside, room.height)
          : room.height,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final room = _roomIn(size);
    final Size(:width, :height) = childSize;
    final double x;
    final double y;
    switch (side) {
      case EditorPopoverSide.above:
        x = anchor.center.dx - width / 2;
        final above = anchor.top - gap - height;
        final below = anchor.bottom + gap;
        y = above >= room.top || below + height > room.bottom ? above : below;
      case EditorPopoverSide.corner:
        final isLtr = direction == TextDirection.ltr;
        final hasAfter = anchor.right + width <= room.right;
        final hasBefore = anchor.left - width >= room.left;
        // Turned only where it fits then; else it is moved, by as little as
        // it takes.
        final isAfter = isLtr ? hasAfter || !hasBefore : !hasBefore && hasAfter;
        x = isAfter ? anchor.right : anchor.left - width;
        y =
            anchor.bottom + height > room.bottom &&
                anchor.top - height >= room.top
            ? anchor.top - height
            : anchor.bottom;
    }
    return Offset(
      x.clamp(room.left, math.max(room.left, room.right - width)),
      y.clamp(room.top, math.max(room.top, room.bottom - height)),
    );
  }

  @override
  bool shouldRelayout(_Place oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.side != side ||
      oldDelegate.free != free ||
      oldDelegate.gap != gap ||
      oldDelegate.maxWidth != maxWidth ||
      oldDelegate.direction != direction;
}
