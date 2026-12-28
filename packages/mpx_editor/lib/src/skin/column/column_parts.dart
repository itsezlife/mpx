import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The controls of a tool in the column of a wide window: [tabs] that stay at
/// the top, and [children] below each other that scroll where the window is
/// too low.
class EditorColumn extends StatelessWidget {
  /// Shows [children].
  const EditorColumn({
    required this.look,
    required this.children,
    this.tabs,
    this.scrollKey,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// At the top, whatever is scrolled.
  final Widget? tabs;

  /// The rest. Each brings its own room at the sides, or is an
  /// [EditorColumnPart].
  final List<Widget> children;

  /// Keeps where it was scrolled to apart from other columns in its place.
  final Object? scrollKey;

  @override
  Widget build(BuildContext context) {
    final column = look.tokens.column;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tabs case final tabs?)
          Padding(
            padding: EdgeInsets.fromLTRB(column.side, 8, column.side, 0),
            child: tabs,
          ),
        Expanded(
          child: ListView(
            key: PageStorageKey(scrollKey),
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            children: children,
          ),
        ),
      ],
    );
  }
}

/// A part of an [EditorColumn] under its name.
class EditorColumnPart extends StatelessWidget {
  /// Shows [child] under [title].
  const EditorColumnPart({
    required this.look,
    required this.child,
    this.title,
    this.end,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// The name; null for none.
  final String? title;

  /// A button at the end of the name's line.
  final Widget? end;

  /// The part.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final column = look.tokens.column;
    return Padding(
      padding: EdgeInsets.fromLTRB(column.side, 12, column.side, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: EditorWord(
                        title,
                        alignment: AlignmentDirectional.centerStart,
                        style: column.title,
                      ),
                    ),
                  ),
                  ?end,
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Cells of the same width in rows, in an [EditorColumnPart].
class EditorCells extends StatelessWidget {
  /// Shows [children], [columns] beside each other.
  const EditorCells({required this.columns, required this.children, super.key});

  static const double _gap = 8;

  /// How many are in a row.
  final int columns;

  /// The cells.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    spacing: _gap,
    children: [
      for (var from = 0; from < children.length; from += columns)
        Row(
          spacing: _gap,
          children: [
            for (var i = from; i < from + columns; i++)
              Expanded(
                child: i < children.length
                    ? children[i]
                    : const SizedBox.shrink(),
              ),
          ],
        ),
    ],
  );
}

/// A choice or a command on a plate of its own: a sign, a name, or both.
class EditorCell extends StatelessWidget {
  /// Creates the cell; it is disabled without [onPressed].
  const EditorCell({
    required this.look,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.hasName = true,
    this.isOn,
    this.isAccented = false,
    this.style,
    super.key,
  });

  /// The look.
  final EditorLook look;

  /// Its name, shown when it [hasName], and read by screen readers.
  final String label;

  /// Its sign.
  final EditorGlyph? glyph;

  /// Whether the name is seen.
  final bool hasName;

  /// Whether it is chosen; null for a command.
  final bool? isOn;

  /// Whether it marks something changed.
  final bool isAccented;

  /// Over the style of the name.
  final TextStyle? style;

  /// What it does; null while it can do nothing.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = look.tokens;
    final column = tokens.column;
    final isOn = this.isOn ?? false;
    final hasMark = isOn || isAccented;
    final color = hasMark ? tokens.accent : tokens.foreground;
    final text = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    return ClipRRect(
      borderRadius: BorderRadius.circular(column.cellRadius),
      child: EditorPress(
        label: label,
        isSelected: this.isOn,
        shape: const EditorPressShape.row(),
        onPressed: onPressed,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : look.motion.choice,
          height: column.cellExtent * text,
          color: isOn ? column.chosen : column.cell,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (glyph case final glyph?)
                EditorGlyphView(glyph, color: color, isOn: hasMark),
              if (glyph != null && hasName) const SizedBox(width: 8),
              if (hasName)
                Flexible(
                  child: Builder(
                    builder: (context) => EditorWord(
                      label,
                      style: tokens.option
                          .merge(style)
                          .copyWith(
                            color: EditorGlyphView.colorOf(
                              context,
                              color,
                              isOn: hasMark,
                            ),
                          ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The parts of a tool, one of them there: signs or names beside each other.
class EditorTabs extends StatelessWidget {
  /// Shows [tabs].
  const EditorTabs({required this.look, required this.tabs, super.key});

  /// The look.
  final EditorLook look;

  /// The tabs, each with its name, a sign that stands for it when it has one,
  /// whether it is there, and the way to it.
  final List<
    ({String label, EditorGlyph? glyph, bool isOn, VoidCallback onPressed})
  >
  tabs;

  @override
  Widget build(BuildContext context) => EditorCells(
    columns: tabs.length,
    children: [
      for (final (:label, :glyph, :isOn, :onPressed) in tabs)
        EditorCell(
          look: look,
          label: label,
          glyph: glyph,
          hasName: glyph == null,
          isOn: isOn,
          onPressed: onPressed,
        ),
    ],
  );
}
