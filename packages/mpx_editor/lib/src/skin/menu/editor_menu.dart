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
          rowExtent: policy.rowExtent,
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

  /// What can be chosen.
  final List<EditorMenuEntry> entries;

  /// What it belongs to.
  final Rect anchor;

  /// What screen readers call it.
  final String label;

  /// What they call the way out of a group.
  final String back;

  /// Asks to take the menu away; called once.
  final VoidCallback onClose;

  /// How the entries lie. A group is a column in any case.
  final EditorMenuForm form;

  /// Where it opens.
  final EditorPopoverSide side;

  /// The least height of an entry.
  final double rowExtent;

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

  void _choose(EditorMenuEntry entry, int index) {
    if (_isOver) return;
    switch (entry) {
      case EditorMenuEntry$Group():
        setState(() => _group = index);
      case EditorMenuEntry$Item(:final onChosen, keepsOpen: true):
        onChosen();
      case EditorMenuEntry$Item(:final onChosen):
        _close();
        onChosen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = _open;
    final entries = group?.entries ?? widget.entries;
    final isRow = widget.form == EditorMenuForm.row && group == null;
    final tokens = widget.tokens;
    return EditorPopover(
      anchor: widget.anchor,
      side: widget.side,
      label: group?.label ?? widget.label,
      tokens: tokens,
      padding: widget.padding,
      maxWidth: isRow ? double.infinity : tokens.maxWidth,
      entries: entries.length,
      isOpen: widget.isOpen,
      onOutdated: widget.closesOnResize ? _close : null,
      builder: (context, share) => SingleChildScrollView(
        key: ValueKey(_group),
        scrollDirection: isRow ? Axis.horizontal : Axis.vertical,
        padding: isRow
            ? const EdgeInsets.symmetric(horizontal: 2)
            : const EdgeInsets.symmetric(vertical: 8),
        child: isRow
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: _lines(entries, share, isRow: true),
              )
            : IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (group != null)
                      _Line(
                        label: group.label,
                        semantics: widget.back,
                        leading: const EditorGlyph.icon(
                          Icons.arrow_back_rounded,
                        ),
                        tokens: tokens,
                        extent: widget.rowExtent,
                        isDimmed: true,
                        onPressed: () => setState(() => _group = null),
                      ),
                    ..._lines(entries, share, isRow: false),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> _lines(
    List<EditorMenuEntry> entries,
    Animation<double> share, {
    required bool isRow,
  }) {
    // Where one has a glyph or a check, the words of all stand in line.
    final hasLeading = !isRow && entries.any((entry) => entry.glyph != null);
    final hasTrailing =
        !isRow &&
        entries.any(
          (entry) => switch (entry) {
            EditorMenuEntry$Group() => true,
            EditorMenuEntry$Item(:final isChecked) => isChecked != null,
          },
        );
    return [
      for (final (index, entry) in entries.indexed)
        _Arriving(
          share: share,
          from: index / entries.length * 0.6,
          shift: widget.side == EditorPopoverSide.above
              ? widget.tokens.shift
              : -widget.tokens.shift,
          child: _Line(
            label: entry.label,
            leading: hasLeading ? entry.glyph : null,
            trailing: switch (entry) {
              _ when !hasTrailing => null,
              EditorMenuEntry$Group() => const EditorGlyph.icon(
                Icons.chevron_right_rounded,
              ),
              EditorMenuEntry$Item(isChecked: true) => const EditorGlyph.icon(
                Icons.check_rounded,
              ),
              EditorMenuEntry$Item() => null,
            },
            hasTrailing: hasTrailing,
            isTrailingDimmed: entry is EditorMenuEntry$Group,
            isChecked: switch (entry) {
              EditorMenuEntry$Item(:final isChecked) => isChecked,
              EditorMenuEntry$Group() => null,
            },
            style: switch (entry) {
              EditorMenuEntry$Item(:final style) => style,
              EditorMenuEntry$Group() => null,
            },
            tokens: widget.tokens,
            extent: widget.rowExtent,
            isWord: isRow,
            onPressed: () => _choose(entry, index),
            onHeld: switch (entry) {
              EditorMenuEntry$Item(:final onHeld?) => () {
                if (!_isOver) onHeld();
              },
              _ => null,
            },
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

class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.tokens,
    required this.extent,
    required this.onPressed,
    this.semantics,
    this.leading,
    this.trailing,
    this.hasTrailing = false,
    this.isTrailingDimmed = false,
    this.isDimmed = false,
    this.isWord = false,
    this.isChecked,
    this.style,
    this.onHeld,
  });

  static const double _glyph = 24;

  final String label;
  final String? semantics;
  final EditorGlyph? leading;
  final EditorGlyph? trailing;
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
      fills: true,
      onPressed: onPressed,
      onHeld: onHeld,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: extent),
        child: isWord
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(widthFactor: 1, heightFactor: 1, child: word),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    if (leading case final leading?) ...[
                      EditorGlyphView(leading, color: color),
                      const SizedBox(width: 16),
                    ],
                    Expanded(child: word),
                    if (hasTrailing) ...[
                      const SizedBox(width: 16),
                      SizedBox.square(
                        dimension: _glyph,
                        child: trailing == null
                            ? null
                            : EditorGlyphView(
                                trailing!,
                                color: isTrailingDimmed
                                    ? tokens.dimmed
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
