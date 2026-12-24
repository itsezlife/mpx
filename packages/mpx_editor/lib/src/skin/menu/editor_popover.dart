import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// Where a popover opens from its anchor.
enum EditorPopoverSide {
  /// Above it, over its middle; under it where there is more room.
  above,

  /// Above it, up and back from the end of its upper side; under it where
  /// there is more room.
  aboveEnd,

  /// Down and forward from its corner, turned where there is no room: a menu
  /// at the pointer.
  corner,
}

/// How a part of a popover grows while that comes: from [from] of its whole,
/// which it has once [until] of the time has gone.
@immutable
final class EditorPopoverGrowth {
  /// Creates the growth.
  const EditorPopoverGrowth({this.from = 0, this.until = 1});

  /// It is whole from the start.
  static const EditorPopoverGrowth none = EditorPopoverGrowth(from: 1);

  /// The share it begins with.
  final double from;

  /// The share of the time after which it is whole; more than 0.
  final double until;

  /// How much of it is there after [time], a share of the whole time.
  double at(double time, {Curve curve = Curves.linear}) =>
      from + (1 - from) * curve.transform((time / until).clamp(0, 1));

  @override
  bool operator ==(Object other) =>
      other is EditorPopoverGrowth &&
      other.from == from &&
      other.until == until;

  @override
  int get hashCode => Object.hash(from, until);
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
    this.leastWidth = 0,
    this.leastEntityWidth = 0,
    this.maxWidth = 280,
    this.word = const TextStyle(fontSize: 14, height: 1.3),
    this.entry = const TextStyle(fontSize: 16, height: 1.3),
    this.comes = const Duration(milliseconds: 150),
    this.comesPerEntry = const Duration(milliseconds: 16),
    this.goes = const Duration(milliseconds: 150),
    this.shift = 6,
    this.stagger = 0.6,
    this.width = EditorPopoverGrowth.none,
    this.height = const EditorPopoverGrowth(),
    this.opacity = const EditorPopoverGrowth(until: 0.4),
    this.curve = Curves.easeOut,
    this.listPadding = 8,
    this.entryPadding = const EdgeInsetsDirectional.symmetric(horizontal: 16),
    this.entryGap = 16,
    this.wordsPadding = 2,
    this.wordPadding = 14,
    this.glyph = 24,
    this.shortcut = const TextStyle(fontSize: 14, height: 1.3),
    this.text = const TextStyle(fontSize: 13, height: 1.3),
    this.separator = const Color(0x24FFFFFF),
    this.separatorWidth = 1,
    this.separatorMargin = 5,
    this.press,
    this.checked,
    this.checkFill = const Color(0xFF40A7E3),
    this.checkExtent = 20,
    this.checkWidth = 2,
    this.checkSign = const EditorGlyph.icon(Icons.check_rounded),
    this.checkSignExtent = 14,
    this.backSign = const EditorGlyph.icon(Icons.arrow_back_rounded),
    this.groupSign = const EditorGlyph.icon(Icons.chevron_right_rounded),
    this.checks = const Duration(milliseconds: 160),
  });

  /// The look in a window: narrow lines, and a plate that grows both ways.
  static const EditorPopoverTokens $Desktop = EditorPopoverTokens(
    fill: Color(0xFF292D33),
    dimmed: Color(0xFF91979E),
    gap: 0,
    leastWidth: 108,
    leastEntityWidth: 156,
    entry: TextStyle(fontSize: 13, height: 1.3),
    comes: Duration(milliseconds: 200),
    comesPerEntry: Duration.zero,
    shift: 0,
    stagger: 0,
    width: EditorPopoverGrowth(from: 0.5, until: 0.6),
    height: EditorPopoverGrowth(from: 0.3, until: 0.9),
    opacity: EditorPopoverGrowth(from: 0.2, until: 0.3),
    curve: Curves.linear,
    entryPadding: EdgeInsetsDirectional.only(start: 15, end: 17),
    entryGap: 15,
    shortcut: TextStyle(fontSize: 13, height: 1.3),
    text: TextStyle(fontSize: 11, height: 1.3),
    separator: Color(0xFF343940),
    press: EditorPressTokens(
      hoverFill: Color(0xFF343940),
      pressFill: Color(0x00000000),
      splash: Color(0xFF3A4047),
      ripple: EditorRipple(),
      cursor: WidgetStateMouseCursor.clickable,
    ),
    checked: Color(0xFF40A7E3),
  );

  /// Behind the content.
  final Color fill;

  /// The words and the glyphs.
  final Color foreground;

  /// What is less important: the way on and back, the shortcuts, a text.
  final Color dimmed;

  /// Around it, on a light picture and a dark one.
  final Color shadow;

  /// The radius of the corners.
  final double radius;

  /// Kept free at the edges of the surface.
  final double margin;

  /// Between it and its anchor.
  final double gap;

  /// The narrowest a column gets.
  final double leastWidth;

  /// The narrowest the menu of an entity gets.
  final double leastEntityWidth;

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

  /// The share of the time over which the entries begin to come one after the
  /// other; with 0 they come together.
  final double stagger;

  /// How wide the plate is as it comes. What is in it is cut to a plate that
  /// is not as wide.
  final EditorPopoverGrowth width;

  /// How high it is.
  final EditorPopoverGrowth height;

  /// How much of all of it is seen.
  final EditorPopoverGrowth opacity;

  /// The curve of [width] and [height].
  final Curve curve;

  /// Above the first entry of a column and under the last.
  final double listPadding;

  /// Around what is in an entry of a column.
  final EdgeInsetsDirectional entryPadding;

  /// Between its sign, its words and what is at its end.
  final double entryGap;

  /// Before the first word of a row and after the last.
  final double wordsPadding;

  /// Beside a word of a row.
  final double wordPadding;

  /// The side of a sign.
  final double glyph;

  /// The keys at the end of an entry, in [dimmed].
  final TextStyle shortcut;

  /// A text between the entries, in [dimmed].
  final TextStyle text;

  /// The line between entries.
  final Color separator;

  /// How thick it is.
  final double separatorWidth;

  /// Above and under it.
  final double separatorMargin;

  /// A line under a pointer and pressed; null for the look of every button.
  final EditorPressTokens? press;

  /// The mark of what is on; null for [foreground].
  final Color? checked;

  /// Behind the mark of what is turned on and off while the menu stays, where
  /// marks stand at the start of a line; its ring is [dimmed] while it is off.
  final Color checkFill;

  /// How wide that mark is.
  final double checkExtent;

  /// How thick its ring is.
  final double checkWidth;

  /// Beside what is on, and on that mark.
  final EditorGlyph checkSign;

  /// How large it is on the mark.
  final double checkSignExtent;

  /// The way out of a group that took the place of the entries.
  final EditorGlyph backSign;

  /// At the end of an entry that opens a group.
  final EditorGlyph groupSign;

  /// How long it takes to come and to go.
  final Duration checks;

  /// These tokens with the given fields replaced.
  EditorPopoverTokens copyWith({
    Color? fill,
    Color? foreground,
    Color? dimmed,
    Color? shadow,
    double? radius,
    double? margin,
    double? gap,
    double? leastWidth,
    double? leastEntityWidth,
    double? maxWidth,
    TextStyle? word,
    TextStyle? entry,
    Duration? comes,
    Duration? comesPerEntry,
    Duration? goes,
    double? shift,
    double? stagger,
    EditorPopoverGrowth? width,
    EditorPopoverGrowth? height,
    EditorPopoverGrowth? opacity,
    Curve? curve,
    double? listPadding,
    EdgeInsetsDirectional? entryPadding,
    double? entryGap,
    double? wordsPadding,
    double? wordPadding,
    double? glyph,
    TextStyle? shortcut,
    TextStyle? text,
    Color? separator,
    double? separatorWidth,
    double? separatorMargin,
    EditorPressTokens? Function()? press,
    Color? Function()? checked,
    Color? checkFill,
    double? checkExtent,
    double? checkWidth,
    EditorGlyph? checkSign,
    double? checkSignExtent,
    EditorGlyph? backSign,
    EditorGlyph? groupSign,
    Duration? checks,
  }) => EditorPopoverTokens(
    fill: fill ?? this.fill,
    foreground: foreground ?? this.foreground,
    dimmed: dimmed ?? this.dimmed,
    shadow: shadow ?? this.shadow,
    radius: radius ?? this.radius,
    margin: margin ?? this.margin,
    gap: gap ?? this.gap,
    leastWidth: leastWidth ?? this.leastWidth,
    leastEntityWidth: leastEntityWidth ?? this.leastEntityWidth,
    maxWidth: maxWidth ?? this.maxWidth,
    word: word ?? this.word,
    entry: entry ?? this.entry,
    comes: comes ?? this.comes,
    comesPerEntry: comesPerEntry ?? this.comesPerEntry,
    goes: goes ?? this.goes,
    shift: shift ?? this.shift,
    stagger: stagger ?? this.stagger,
    width: width ?? this.width,
    height: height ?? this.height,
    opacity: opacity ?? this.opacity,
    curve: curve ?? this.curve,
    listPadding: listPadding ?? this.listPadding,
    entryPadding: entryPadding ?? this.entryPadding,
    entryGap: entryGap ?? this.entryGap,
    wordsPadding: wordsPadding ?? this.wordsPadding,
    wordPadding: wordPadding ?? this.wordPadding,
    glyph: glyph ?? this.glyph,
    shortcut: shortcut ?? this.shortcut,
    text: text ?? this.text,
    separator: separator ?? this.separator,
    separatorWidth: separatorWidth ?? this.separatorWidth,
    separatorMargin: separatorMargin ?? this.separatorMargin,
    press: press == null ? this.press : press(),
    checked: checked == null ? this.checked : checked(),
    checkFill: checkFill ?? this.checkFill,
    checkExtent: checkExtent ?? this.checkExtent,
    checkWidth: checkWidth ?? this.checkWidth,
    checkSign: checkSign ?? this.checkSign,
    checkSignExtent: checkSignExtent ?? this.checkSignExtent,
    backSign: backSign ?? this.backSign,
    groupSign: groupSign ?? this.groupSign,
    checks: checks ?? this.checks,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorPopoverTokens &&
      other.fill == fill &&
      other.foreground == foreground &&
      other.dimmed == dimmed &&
      other.shadow == shadow &&
      other.radius == radius &&
      other.margin == margin &&
      other.gap == gap &&
      other.leastWidth == leastWidth &&
      other.leastEntityWidth == leastEntityWidth &&
      other.maxWidth == maxWidth &&
      other.word == word &&
      other.entry == entry &&
      other.comes == comes &&
      other.comesPerEntry == comesPerEntry &&
      other.goes == goes &&
      other.shift == shift &&
      other.stagger == stagger &&
      other.width == width &&
      other.height == height &&
      other.opacity == opacity &&
      other.curve == curve &&
      other.listPadding == listPadding &&
      other.entryPadding == entryPadding &&
      other.entryGap == entryGap &&
      other.wordsPadding == wordsPadding &&
      other.wordPadding == wordPadding &&
      other.glyph == glyph &&
      other.shortcut == shortcut &&
      other.text == text &&
      other.separator == separator &&
      other.separatorWidth == separatorWidth &&
      other.separatorMargin == separatorMargin &&
      other.press == press &&
      other.checked == checked &&
      other.checkFill == checkFill &&
      other.checkExtent == checkExtent &&
      other.checkWidth == checkWidth &&
      other.checkSign == checkSign &&
      other.checkSignExtent == checkSignExtent &&
      other.backSign == backSign &&
      other.groupSign == groupSign &&
      other.checks == checks;

  @override
  int get hashCode => Object.hashAll([
    fill,
    foreground,
    dimmed,
    shadow,
    radius,
    margin,
    gap,
    leastWidth,
    leastEntityWidth,
    maxWidth,
    word,
    entry,
    comes,
    comesPerEntry,
    goes,
    shift,
    stagger,
    width,
    height,
    opacity,
    curve,
    listPadding,
    entryPadding,
    entryGap,
    wordsPadding,
    wordPadding,
    glyph,
    shortcut,
    text,
    separator,
    separatorWidth,
    separatorMargin,
    press,
    checked,
    checkFill,
    checkExtent,
    checkWidth,
    checkSign,
    checkSignExtent,
    backSign,
    groupSign,
    checks,
  ]);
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
    final isOnTop = widget.side != EditorPopoverSide.corner;
    final plate = _Plate(
      _share,
      tokens,
      growsUp: isOnTop,
      // From where it is held: the start of the side it stands on, or its end.
      hold: switch (widget.side) {
        EditorPopoverSide.above => 0.5,
        EditorPopoverSide.corner => 0,
        EditorPopoverSide.aboveEnd => 1,
      },
      direction: Directionality.of(context),
    );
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
                  opacity: tokens.opacity,
                  child: CustomPaint(
                    painter: _PlatePainter(plate),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(tokens.radius),
                      clipper: tokens.width == EditorPopoverGrowth.none
                          ? null
                          : _PlateClipper(plate),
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
    required this.opacity,
    required this.child,
  });

  final Animation<double> share;
  final bool isOpen;
  final EditorPopoverGrowth opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: isOpen ? share.drive(Animatable.fromCallback(opacity.at)) : share,
    child: child,
  );
}

/// How much of the plate is there.
@immutable
class _Plate {
  const _Plate(
    this.share,
    this.tokens, {
    required this.growsUp,
    required this.hold,
    required this.direction,
  });

  final Animation<double> share;
  final EditorPopoverTokens tokens;
  final bool growsUp;
  final double hold;
  final TextDirection direction;

  RRect of(Size size) {
    double grown(double whole, EditorPopoverGrowth growth) {
      final least = math.min(whole, 2 * tokens.radius);
      return least +
          (whole - least) * growth.at(share.value, curve: tokens.curve);
    }

    final height = grown(size.height, tokens.height);
    final width = grown(size.width, tokens.width);
    final hold = direction == TextDirection.ltr ? this.hold : 1 - this.hold;
    return RRect.fromRectAndRadius(
      Rect.fromLTWH(
        (size.width - width) * hold,
        growsUp ? size.height - height : 0,
        width,
        height,
      ),
      Radius.circular(tokens.radius),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _Plate &&
      other.share == share &&
      other.tokens == tokens &&
      other.growsUp == growsUp &&
      other.hold == hold &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(share, tokens, growsUp, hold, direction);
}

class _PlatePainter extends CustomPainter {
  _PlatePainter(this.plate) : super(repaint: plate.share);

  final _Plate plate;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = plate.of(size);
    canvas
      ..drawRRect(
        shape.shift(const Offset(0, 1)),
        Paint()
          ..color = plate.tokens.shadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      ..drawRRect(shape, Paint()..color = plate.tokens.fill);
  }

  @override
  bool shouldRepaint(_PlatePainter oldDelegate) => oldDelegate.plate != plate;
}

class _PlateClipper extends CustomClipper<RRect> {
  _PlateClipper(this.plate) : super(reclip: plate.share);

  final _Plate plate;

  @override
  RRect getClip(Size size) => plate.of(size);

  @override
  bool shouldReclip(_PlateClipper oldClipper) => oldClipper.plate != plate;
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
      maxHeight: side != EditorPopoverSide.corner && beside >= _least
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
      case EditorPopoverSide.above || EditorPopoverSide.aboveEnd:
        x = switch (direction) {
          _ when side == EditorPopoverSide.above =>
            anchor.center.dx - width / 2,
          TextDirection.ltr => anchor.right - width,
          TextDirection.rtl => anchor.left,
        };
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
