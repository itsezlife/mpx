import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_entry.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_policy.dart';
import 'package:mpx_editor/src/skin/menu/editor_popover.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The one menu of the editor: a row of words or a column, beside what it
/// belongs to.
///
/// A button opens one with [show]; a tool that keeps its own menu open and
/// closed lays the widget over the picture. The first choice counts, whatever
/// else is tapped while the menu goes.
class EditorMenu extends StatefulWidget {
  /// Shows [entries] beside [anchor].
  const EditorMenu({
    required this.entries,
    required this.anchor,
    required this.label,
    required this.back,
    required this.onClose,
    this.form = EditorMenuForm.column,
    this.side = EditorPopoverSide.above,
    this.rowExtent = 48,
    this.check = EditorMenuCheck.end,
    this.opensBeside = false,
    this.tokens = const EditorPopoverTokens(),
    this.padding = EdgeInsets.zero,
    this.isOpen = true,
    this.closesOnResize = true,
    super.key,
  });

  /// Opens a column over the surface that `surface.popups` is of, beside the
  /// widget of [context]. While something is up already nothing opens: a
  /// burst of taps is one menu.
  ///
  /// [entries] are built anew when [listenable] says so. [keepsKeyboard]
  /// leaves an open keyboard as it is, for what goes on with typing.
  static Future<void> show(
    BuildContext context, {
    required EditPopups popups,
    required String label,
    required String back,
    required List<EditorMenuEntry> Function() entries,
    Listenable? listenable,
    EditorMenuPolicy policy = EditorMenuPolicy.$Android,
    EditorPopoverTokens tokens = const EditorPopoverTokens(),
    bool keepsKeyboard = false,
  }) {
    final anchor = anchorOf(context);
    if (anchor == null) return Future.value();
    return popups.show<bool>(
      keepsKeyboard: keepsKeyboard,
      (context, close) => ListenableBuilder(
        listenable: listenable ?? const AlwaysStoppedAnimation(0),
        builder: (context, _) => EditorMenu(
          entries: entries(),
          anchor: anchor,
          label: label,
          back: back,
          side: policy.buttonSide,
          rowExtent: policy.rowExtent,
          check: policy.check,
          opensBeside: policy.opensBeside,
          tokens: tokens,
          padding: paddingOf(context),
          onClose: close,
        ),
      ),
    );
  }

  /// Where the widget of [context] lies in the surface; null before it is
  /// laid out.
  static Rect? anchorOf(BuildContext context) {
    final button = context.findRenderObject();
    final surface = Overlay.of(context).context.findRenderObject();
    if (button is! RenderBox || !button.hasSize || surface == null) return null;
    return MatrixUtils.transformRect(
      button.getTransformTo(surface),
      Offset.zero & button.size,
    );
  }

  /// What the device's edges and the keyboard take of the surface.
  static EdgeInsets paddingOf(BuildContext context) {
    final MediaQueryData(:viewPadding, :viewInsets) = MediaQuery.of(context);
    return viewPadding.copyWith(
      bottom: viewInsets.bottom > viewPadding.bottom
          ? viewInsets.bottom
          : viewPadding.bottom,
    );
  }

  static const EditorGlyph _check = EditorGlyph.icon(Icons.check_rounded);

  /// What can be chosen.
  final List<EditorMenuEntry> entries;

  /// What it belongs to.
  final Rect anchor;

  /// What screen readers call it.
  final String label;

  /// What they call the way out of a group that took the place of the entries.
  final String back;

  /// Asks to take the menu away; called once.
  final VoidCallback onClose;

  /// How the entries lie. A group is a column in any case.
  final EditorMenuForm form;

  /// Where it opens.
  final EditorPopoverSide side;

  /// The least height of an entry.
  final double rowExtent;

  /// Where an entry that is on has its mark, in a column.
  final EditorMenuCheck check;

  /// Whether a group opens in a menu beside this one; else it takes the place
  /// of the entries.
  final bool opensBeside;

  /// The look.
  final EditorPopoverTokens tokens;

  /// What the edges of the surface take.
  final EdgeInsets padding;

  /// Whether it is there.
  final bool isOpen;

  /// Whether it closes when the surface gets another size: [anchor] is where
  /// the button was.
  final bool closesOnResize;

  @override
  State<EditorMenu> createState() => _EditorMenuState();
}

class _EditorMenuState extends State<EditorMenu> {
  // The place of the open group in the entries.
  int? _group;
  // Its line, for a menu beside this one.
  Rect _groupAnchor = Rect.zero;
  bool _isOver = false;

  @override
  void didUpdateWidget(EditorMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isOpen && !oldWidget.isOpen) {
      _isOver = false;
      _group = null;
    }
  }

  EditorMenuEntry$Group? get _open => switch (_group) {
    final index? when index < widget.entries.length =>
      switch (widget.entries[index]) {
        final EditorMenuEntry$Group group => group,
        _ => null,
      },
    _ => null,
  };

  void _close() {
    if (_isOver) return;
    _isOver = true;
    widget.onClose();
  }

  void _choose(EditorMenuEntry$Item entry) {
    if (_isOver) return;
    if (!entry.keepsOpen) _close();
    entry.onChosen();
  }

  // [line] is the one that was chosen.
  void _openGroup(int index, BuildContext line) {
    if (_isOver || _group == index) return;
    if (widget.opensBeside) {
      final box = line.findRenderObject()! as RenderBox;
      final place = MatrixUtils.transformRect(
        box.getTransformTo(context.findRenderObject()),
        Offset.zero & box.size,
      );
      // The first line of the group stands beside its own.
      final top = place.top - widget.tokens.listPadding;
      _groupAnchor = Rect.fromLTRB(place.left, top, place.right, top);
    }
    setState(() => _group = index);
  }

  void _closeGroup() {
    if (_group != null) setState(() => _group = null);
  }

  @override
  Widget build(BuildContext context) {
    final group = _open;
    if (!widget.opensBeside) {
      return _buildPopover(
        entries: group?.entries ?? widget.entries,
        label: group?.label ?? widget.label,
        isRow: widget.form == EditorMenuForm.row && group == null,
        way: group,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildPopover(
          entries: widget.entries,
          label: widget.label,
          isRow: widget.form == EditorMenuForm.row,
        ),
        if (group != null)
          KeyedSubtree(
            key: ValueKey(_group),
            child: _buildPopover(
              entries: group.entries,
              label: group.label,
              isRow: false,
              isBeside: true,
            ),
          ),
      ],
    );
  }

  // [way] is the group whose entries these are in place of the menu's own.
  Widget _buildPopover({
    required List<EditorMenuEntry> entries,
    required String label,
    required bool isRow,
    EditorMenuEntry$Group? way,
    bool isBeside = false,
  }) {
    final tokens = widget.tokens;
    final side = isBeside ? EditorPopoverSide.corner : widget.side;
    List<Widget> lines(Animation<double> share) => _lines(
      entries,
      share,
      isRow: isRow,
      isBeside: isBeside,
      shift: side == EditorPopoverSide.corner ? -tokens.shift : tokens.shift,
    );
    return EditorPopover(
      anchor: isBeside ? _groupAnchor : widget.anchor,
      side: side,
      label: label,
      tokens: tokens,
      padding: widget.padding,
      maxWidth: isRow ? double.infinity : tokens.maxWidth,
      entries: entries.length,
      isOpen: widget.isOpen,
      onOutdated: widget.closesOnResize && !isBeside ? _close : null,
      builder: (context, share) => _pressed(
        SingleChildScrollView(
          key: ValueKey(way == null ? null : _group),
          scrollDirection: isRow ? Axis.horizontal : Axis.vertical,
          padding: isRow
              ? EdgeInsets.symmetric(horizontal: tokens.wordsPadding)
              : EdgeInsets.symmetric(vertical: tokens.listPadding),
          child: isRow
              ? Row(mainAxisSize: MainAxisSize.min, children: lines(share))
              : ConstrainedBox(
                  constraints: BoxConstraints(minWidth: tokens.leastWidth),
                  child: IntrinsicWidth(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (way != null)
                          _Line(
                            label: way.label,
                            semantics: widget.back,
                            leading: const EditorGlyph.icon(
                              Icons.arrow_back_rounded,
                            ),
                            tokens: tokens,
                            extent: widget.rowExtent,
                            isDimmed: true,
                            onPressed: _closeGroup,
                          ),
                        ...lines(share),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _pressed(Widget child) => switch (widget.tokens.press) {
    null => child,
    final press => EditorPressScope(
      // A host's own effect is that of the menus too.
      tokens: press.builder != null
          ? press
          : press.copyWith(builder: () => EditorPressScope.of(context).builder),
      child: child,
    ),
  };

  List<Widget> _lines(
    List<EditorMenuEntry> entries,
    Animation<double> share, {
    required bool isRow,
    required bool isBeside,
    required double shift,
  }) {
    final tokens = widget.tokens;
    final checksAtStart = widget.check == EditorMenuCheck.start;
    bool canBeOn(EditorMenuEntry entry) =>
        entry is EditorMenuEntry$Item && entry.isChecked != null;
    // Where one has a glyph or a check, the words of all stand in line.
    final hasLeading =
        !isRow &&
        entries.any(
          (entry) => switch (entry) {
            EditorMenuEntry$Item(glyph: _?) ||
            EditorMenuEntry$Group(glyph: _?) => true,
            _ => checksAtStart && canBeOn(entry),
          },
        );
    // At the start only a menu that has room for it there keeps some.
    final keepsRoom = hasLeading && checksAtStart;
    final hasTrailing =
        !isRow &&
        entries.any(
          (entry) =>
              entry is EditorMenuEntry$Group ||
              !checksAtStart && canBeOn(entry),
        );
    // The pointer on another line puts the group beside the menu away.
    Widget hovers(int index, Widget child, {required bool isGroup}) =>
        !widget.opensBeside || isBeside
        ? child
        : Builder(
            builder: (line) => MouseRegion(
              opaque: false,
              onEnter: (_) => isGroup ? _openGroup(index, line) : _closeGroup(),
              child: child,
            ),
          );
    const check = EditorMenu._check;
    Widget build(EditorMenuEntry entry, int index) => switch (entry) {
      EditorMenuEntry$Item(:final label, :final glyph, :final isChecked) =>
        _Line(
          label: label,
          semantics: entry.semantics,
          turns: checksAtStart && entry.keepsOpen ? isChecked : null,
          leading: switch (hasLeading) {
            false => null,
            true when checksAtStart && (isChecked ?? false) => check,
            true => glyph,
          },
          keepsRoom: keepsRoom,
          trailing: hasTrailing && !checksAtStart && (isChecked ?? false)
              ? check
              : null,
          hasTrailing: hasTrailing,
          shortcut: isRow ? null : entry.shortcut,
          isChecked: isChecked,
          style: entry.style,
          tokens: tokens,
          extent: widget.rowExtent,
          isWord: isRow,
          onPressed: () => _choose(entry),
          onHeld: switch (entry.onHeld) {
            final onHeld? => () {
              if (!_isOver) onHeld();
            },
            null => null,
          },
        ),
      EditorMenuEntry$Group(:final label, :final glyph) => Builder(
        builder: (line) => _Line(
          label: label,
          leading: hasLeading ? glyph : null,
          keepsRoom: keepsRoom,
          trailing: hasTrailing
              ? const EditorGlyph.icon(Icons.chevron_right_rounded)
              : null,
          hasTrailing: hasTrailing,
          isTrailingDimmed: true,
          tokens: tokens,
          extent: widget.rowExtent,
          isWord: isRow,
          onPressed: () => _openGroup(index, line),
        ),
      ),
      EditorMenuEntry$Separator() =>
        isRow
            ? const SizedBox.shrink()
            : Padding(
                padding: EdgeInsets.symmetric(vertical: tokens.separatorMargin),
                child: ColoredBox(
                  color: tokens.separator,
                  child: SizedBox(height: tokens.separatorWidth),
                ),
              ),
      EditorMenuEntry$Text(:final text) => Padding(
        padding: tokens.entryPadding.add(
          EdgeInsets.symmetric(vertical: tokens.separatorMargin),
        ),
        child: Text(
          text,
          style: DefaultTextStyle.of(
            context,
          ).style.merge(tokens.text).copyWith(color: tokens.dimmed),
        ),
      ),
      EditorMenuEntry$Custom(:final builder) => Builder(
        builder: (context) => builder(context, _close),
      ),
    };
    return [
      for (final (index, entry) in entries.indexed)
        _Arriving(
          share: share,
          from: index / entries.length * tokens.stagger,
          shift: shift,
          child: hovers(
            index,
            build(entry, index),
            isGroup: entry is EditorMenuEntry$Group,
          ),
        ),
    ];
  }
}

/// An entry on its way to its place, each a little after the last.
class _Arriving extends StatelessWidget {
  const _Arriving({
    required this.share,
    required this.from,
    required this.shift,
    required this.child,
  });

  final Animation<double> share;
  final double from;
  final double shift;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: share,
    child: child,
    builder: (context, child) {
      final there = Interval(
        from,
        from + 0.4,
        curve: Curves.easeOut,
      ).transform(share.value);
      return Opacity(
        opacity: there,
        child: Transform.translate(
          offset: Offset(0, shift * (1 - there)),
          child: child,
        ),
      );
    },
  );
}

/// The mark of what is turned on and off while the menu stays: a ring, over
/// which a full one with its check comes.
class _Turns extends StatelessWidget {
  const _Turns({required this.isOn, required this.tokens});

  final bool isOn;
  final EditorPopoverTokens tokens;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: isOn ? 1 : 0),
    duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false
        ? Duration.zero
        : tokens.checks,
    builder: (context, share, _) => SizedBox.square(
      dimension: tokens.checkExtent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (share < 1)
            Opacity(
              opacity: 1 - share,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: tokens.dimmed,
                    width: tokens.checkWidth,
                  ),
                ),
              ),
            ),
          if (share > 0)
            Opacity(
              opacity: share,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.checkFill,
                ),
                child: Center(
                  child: EditorGlyphView(
                    EditorMenu._check,
                    color: tokens.foreground,
                    size: tokens.checkExtent * 0.7,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.tokens,
    required this.extent,
    required this.onPressed,
    this.semantics,
    this.leading,
    this.turns,
    this.keepsRoom = false,
    this.trailing,
    this.shortcut,
    this.hasTrailing = false,
    this.isTrailingDimmed = false,
    this.isDimmed = false,
    this.isWord = false,
    this.isChecked,
    this.style,
    this.onHeld,
  });

  final String label;
  final String? semantics;
  final EditorGlyph? leading;
  // For what is turned on and off: a mark that does the same, in its place.
  final bool? turns;
  // For a sign the entry has not, beside others that have one.
  final bool keepsRoom;
  final EditorGlyph? trailing;
  final String? shortcut;
  final bool hasTrailing;
  final bool isTrailingDimmed;
  final bool isDimmed;
  final bool isWord;
  final bool? isChecked;
  final TextStyle? style;
  final EditorPopoverTokens tokens;
  final double extent;
  final VoidCallback onPressed;
  final VoidCallback? onHeld;

  @override
  Widget build(BuildContext context) {
    final EditorPopoverTokens(:glyph, entryGap: gap) = tokens;
    final color = isDimmed ? tokens.dimmed : tokens.foreground;
    final word = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DefaultTextStyle.of(context).style
          .merge(isWord ? tokens.word : tokens.entry)
          .merge(style)
          .copyWith(color: color),
    );
    return EditorPress(
      label: semantics ?? label,
      isSelected: isChecked,
      shape: const EditorPressShape.row(),
      onPressed: onPressed,
      onHeld: onHeld,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: extent),
        child: isWord
            ? Padding(
                padding: EdgeInsets.symmetric(horizontal: tokens.wordPadding),
                child: Center(widthFactor: 1, heightFactor: 1, child: word),
              )
            : Padding(
                padding: tokens.entryPadding,
                child: Row(
                  children: [
                    if (turns case final isOn?) ...[
                      SizedBox.square(
                        dimension: glyph,
                        child: Center(
                          child: _Turns(isOn: isOn, tokens: tokens),
                        ),
                      ),
                      SizedBox(width: gap),
                    ] else if (leading case final leading?) ...[
                      EditorGlyphView(
                        leading,
                        color: leading == EditorMenu._check
                            ? tokens.checked ?? color
                            : color,
                        size: glyph,
                      ),
                      SizedBox(width: gap),
                    ] else if (keepsRoom)
                      SizedBox(width: glyph + gap),
                    Expanded(child: word),
                    if (shortcut case final shortcut?) ...[
                      SizedBox(width: gap),
                      Text(
                        shortcut,
                        maxLines: 1,
                        style: DefaultTextStyle.of(context).style
                            .merge(tokens.shortcut)
                            .copyWith(color: tokens.dimmed),
                      ),
                    ],
                    if (hasTrailing) ...[
                      SizedBox(width: gap),
                      SizedBox.square(
                        dimension: glyph,
                        child: trailing == null
                            ? null
                            : EditorGlyphView(
                                trailing!,
                                size: glyph,
                                color: isTrailingDimmed
                                    ? tokens.dimmed
                                    : trailing == EditorMenu._check
                                    ? tokens.checked ?? tokens.foreground
                                    : tokens.foreground,
                              ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
