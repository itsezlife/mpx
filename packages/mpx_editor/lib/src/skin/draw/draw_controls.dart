import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_colour.dart';
import 'package:mpx_editor/src/skin/draw/draw_look.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_entry.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_policy.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The pill with the row of the drawing that is there: the brushes, what a
/// text looks like, or what the host has.
class EditorDrawControls extends StatelessWidget {
  /// The controls of [surface].
  const EditorDrawControls({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The shapes, in the order they are offered in.
  static const List<PaintShapeKind> shapes = [
    PaintShapeKind.ellipse,
    PaintShapeKind.rectangle,
    PaintShapeKind.star,
    PaintShapeKind.bubble,
    PaintShapeKind.arrow,
  ];

  /// Opens the shapes to choose from, in a menu on the button of [context].
  static void openShapes(
    BuildContext context, {
    required EditorDrawActions actions,
    required EditorLook look,
  }) {
    final surface = actions.surface;
    final paint = surface.session.paint;
    final EditorLook(draw: EditorDrawLook(:labels, :glyphs, :popover)) = look;
    final policy =
        look.draw.menu ??
        EditorMenuPolicy.forEnvironment(surface.policy.environment);
    void turnFill() => paint.setFillsShapes(fills: !paint.value.fillsShapes);
    unawaited(
      EditorMenu.show(
        context,
        popups: surface.popups,
        label: labels.addShape,
        back: labels.back,
        policy: policy,
        tokens: popover,
        listenable: paint,
        entries: () => [
          for (final kind in shapes)
            EditorMenuEntry.item(
              label: labels.nameOfShape(kind),
              glyph: glyphs.ofShape(kind, isFilled: paint.value.fillsShapes),
              onChosen: () => actions.takeShape(kind),
              onHeld: policy.holdsToFill ? turnFill : null,
            ),
          if (policy.showsAll) const EditorMenuEntry.separator(),
          if (!policy.holdsToFill)
            EditorMenuEntry.item(
              label: labels.filled,
              glyph: glyphs.filled,
              isChecked: paint.value.fillsShapes,
              keepsOpen: true,
              onChosen: turnFill,
            ),
          if (paint.value.shape != null) ...[
            if (policy.showsAll) const EditorMenuEntry.separator(),
            if (paint.policy.duplicate != null)
              EditorMenuEntry.item(
                label: labels.duplicate,
                glyph: glyphs.duplicate,
                shortcut: EditShortcut.duplicate.nameIn(
                  surface.policy.shortcuts,
                ),
                onChosen: paint.duplicateShape,
              ),
            EditorMenuEntry.item(
              label: labels.delete,
              glyph: glyphs.delete,
              shortcut: EditShortcut.delete.nameIn(surface.policy.shortcuts),
              onChosen: paint.removeShape,
            ),
          ],
        ],
      ),
    );
  }

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The letters of [typeface], for its name.
  static TextStyle lettersOf(EntityTypeface typeface) => TextStyle(
    fontFamily: typeface.families.firstOrNull,
    fontFamilyFallback: typeface.families.skip(1).toList(),
    fontWeight: typeface.weight,
    fontStyle: typeface.isItalic ? FontStyle.italic : FontStyle.normal,
  );

  @override
  Widget build(BuildContext context) {
    final actions = EditorDrawActions(surface);
    final tokens = look.draw.tokens;
    return ListenableBuilder(
      listenable: actions.changes,
      builder: (context, _) => Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: tokens.maxWidth),
          child: Padding(
            padding: EdgeInsets.all(tokens.margin),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.pill,
                borderRadius: BorderRadius.circular(tokens.pillRadius),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tokens.pillRadius),
                child: SizedBox(
                  height: tokens.pillExtent,
                  child: EditorDrawRow(actions: actions, look: look),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The row of the drawing that is there, without a plate: the brushes, what a
/// text looks like, or what the host has. Build it anew when
/// [EditorDrawActions.changes] says so.
class EditorDrawRow extends StatelessWidget {
  /// The row of [actions].
  const EditorDrawRow({
    required this.actions,
    required this.look,
    this.hasAdding = true,
    this.onColours,
    super.key,
  });

  /// What it does.
  final EditorDrawActions actions;

  /// The look.
  final EditorLook look;

  /// Whether the shapes and another text are added from here; not where the
  /// bar has them.
  final bool hasAdding;

  /// Shows the colours another way than beside their button.
  final VoidCallback? onColours;

  @override
  Widget build(BuildContext context) {
    final section = actions.section;
    return _Changing(
      tokens: look.draw.tokens,
      child: KeyedSubtree(
        key: ValueKey(section),
        child: switch (section) {
          EditorDrawSection.paint => _BrushRow(
            actions,
            look,
            hasShapes: hasAdding && actions.hasShapes,
            onColours: onColours,
          ),
          EditorDrawSection.stickers => _ContentRow(actions, look),
          EditorDrawSection.text => _TextRow(
            actions,
            look,
            hasAdding: hasAdding,
            onColours: onColours,
          ),
        },
      ),
    );
  }
}

/// One row gives way to another: the first is gone before the second is seen.
class _Changing extends StatelessWidget {
  const _Changing({required this.tokens, required this.child});

  static const double _shift = 16;
  static const double _least = 0.6;

  final EditorDrawTokens tokens;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : tokens.changes,
    transitionBuilder: (child, share) => AnimatedBuilder(
      animation: share,
      child: child,
      builder: (context, child) {
        final isGoing = share.status == AnimationStatus.reverse;
        final there = tokens.curve.transform(share.value);
        return IgnorePointer(
          ignoring: isGoing,
          child: ExcludeSemantics(
            excluding: isGoing,
            child: Opacity(
              opacity: const Interval(0.75, 1).transform(there),
              child: Transform.translate(
                offset: Offset(0, (isGoing ? -1 : 1) * _shift * (1 - there)),
                child: Transform.scale(
                  scale: _least + (1 - _least) * there,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    ),
    child: child,
  );
}

class _BrushRow extends StatelessWidget {
  const _BrushRow(
    this.actions,
    this.look, {
    required this.hasShapes,
    required this.onColours,
  });

  final EditorDrawActions actions;
  final EditorLook look;
  final bool hasShapes;
  final VoidCallback? onColours;

  @override
  Widget build(BuildContext context) {
    final EditorLook(draw: EditorDrawLook(:labels, :glyphs, :tokens)) = look;
    final paint = actions.surface.session.paint;
    final brushes = actions.hasBrushes ? paint.brushes : const <PaintBrush>[];
    final shape = actions.shape;
    // A shape whose button is not in the row has no mark in it.
    final chosen = switch (shape) {
      null => brushes.indexOf(paint.value.brush),
      _ => hasShapes ? brushes.length : -1,
    };
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: EditorColourButton(
              actions: actions,
              look: look,
              onPressed: onColours,
            ),
          ),
          Expanded(
            flex: brushes.length + (hasShapes ? 1 : 0),
            child: _Sliding(
              count: brushes.length,
              onOver: (index) => actions.takeBrush(brushes[index]),
              child: _Chosen(
                index: chosen,
                count: brushes.length + (hasShapes ? 1 : 0),
                tokens: tokens,
                child: Row(
                  children: [
                    for (final brush in brushes)
                      Expanded(
                        child: _GlyphCell(
                          glyph: glyphs.ofBrush(brush),
                          label: labels.nameOfBrush(brush),
                          isChosen: actions.brush == brush,
                          tokens: tokens,
                          onPressed: () => actions.takeBrush(brush),
                        ),
                      ),
                    if (hasShapes)
                      Expanded(
                        child: Builder(
                          builder: (context) => _GlyphCell(
                            glyph: shape == null
                                ? glyphs.add
                                : glyphs.ofShape(
                                    shape,
                                    isFilled: paint.value.fillsShapes,
                                  ),
                            label: shape == null
                                ? labels.addShape
                                : '${labels.addShape}, '
                                      '${labels.nameOfShape(shape)}',
                            isChosen: shape != null,
                            tokens: tokens,
                            onPressed: () => EditorDrawControls.openShapes(
                              context,
                              actions: actions,
                              look: look,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final cells = 1 + brushes.length + (hasShapes ? 1 : 0);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 24 + cells * tokens.cell),
        child: row,
      ),
    );
  }
}

class _GlyphCell extends StatelessWidget {
  const _GlyphCell({
    required this.glyph,
    required this.label,
    required this.tokens,
    required this.onPressed,
    this.isChosen,
  });

  final EditorGlyph glyph;
  final String label;
  final EditorDrawTokens tokens;
  final VoidCallback onPressed;
  final bool? isChosen;

  @override
  Widget build(BuildContext context) => EditorPress(
    label: label,
    isSelected: isChosen,
    shape: const EditorPressShape.circle(20),
    onPressed: onPressed,
    child: SizedBox(
      height: tokens.pillExtent,
      child: Center(
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : tokens.fades,
          child: EditorGlyphView(
            glyph,
            key: ValueKey(glyph),
            color: tokens.foreground,
            size: tokens.glyph,
            isOn: isChosen ?? false,
          ),
        ),
      ),
    ),
  );
}

/// A finger that slides along the brushes takes the one it is over.
class _Sliding extends StatelessWidget {
  const _Sliding({
    required this.count,
    required this.onOver,
    required this.child,
  });

  final int count;
  final ValueChanged<int> onOver;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragUpdate: count == 0
          ? null
          : (details) {
              final Size(:width) = context.size!;
              final cells = switch (child) {
                _Chosen(:final count) => count,
                _ => count,
              };
              final x = details.localPosition.dx;
              final index = ((isRtl ? width - x : x) / width * cells).floor();
              if (index >= 0 && index < count) onOver(index);
            },
      child: child,
    );
  }
}

/// The round mark behind the chosen cell, none where that is less than 0. On
/// its way to another it may get small and large again.
class _Chosen extends StatefulWidget {
  const _Chosen({
    required this.index,
    required this.count,
    required this.tokens,
    required this.child,
  });

  final int index;
  final int count;
  final EditorDrawTokens tokens;
  final Widget child;

  @override
  State<_Chosen> createState() => _ChosenState();
}

class _ChosenState extends State<_Chosen> with SingleTickerProviderStateMixin {
  late final AnimationController _way = AnimationController(
    vsync: this,
    value: 1,
  );
  late double _from = widget.index.toDouble();

  double get _share => widget.tokens.curve.transform(_way.value);

  @override
  void didUpdateWidget(_Chosen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (oldWidget.index < 0 || widget.index < 0) {
      _from = widget.index.toDouble();
      _way.value = 1;
      return;
    }
    _from += (oldWidget.index - _from) * _share;
    _way
      ..duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : widget.tokens.chooses
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ChosenPainter(this, Directionality.of(context)),
    child: widget.child,
  );
}

class _ChosenPainter extends CustomPainter {
  _ChosenPainter(this.state, this.direction)
    : to = state.widget.index,
      count = state.widget.count,
      tokens = state.widget.tokens,
      super(repaint: state._way);

  final _ChosenState state;
  final TextDirection direction;
  final int to;
  final int count;
  final EditorDrawTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    if (to < 0 || count == 0) return;
    final share = state._share;
    final cell = size.width / count;
    final x = (state._from + (to - state._from) * share + 0.5) * cell;
    final EditorDrawTokens(:chosenRadius, chosenLeast: least) = tokens;
    final there = least + (1 - least) * ((share - 0.5).abs() * 4).clamp(0, 1);
    canvas.drawCircle(
      Offset(
        direction == TextDirection.rtl ? size.width - x : x,
        size.height / 2,
      ),
      math.min(chosenRadius, cell / 2 + 2) * there,
      Paint()..color = tokens.chosen,
    );
  }

  @override
  bool shouldRepaint(_ChosenPainter oldDelegate) =>
      oldDelegate.to != to ||
      oldDelegate.count != count ||
      oldDelegate.tokens != tokens ||
      oldDelegate.direction != direction;
}

class _TextRow extends StatelessWidget {
  const _TextRow(
    this.actions,
    this.look, {
    required this.hasAdding,
    required this.onColours,
  });

  static const double _cell = 40;

  final EditorDrawActions actions;
  final EditorLook look;
  final bool hasAdding;
  final VoidCallback? onColours;

  void _openTypefaces(BuildContext context) {
    final surface = actions.surface;
    final entities = surface.session.entities;
    final EditorLook(draw: EditorDrawLook(:labels, :popover)) = look;
    unawaited(
      EditorMenu.show(
        context,
        popups: surface.popups,
        label: labels.typeface,
        back: labels.back,
        policy:
            look.draw.menu ??
            EditorMenuPolicy.forEnvironment(surface.policy.environment),
        tokens: popover,
        keepsKeyboard: true,
        listenable: entities,
        entries: () => [
          for (final (index, MapEntry(:key, :value))
              in entities.policy.typefaces.all.entries.indexed)
            EditorMenuEntry.item(
              label: labels.nameOfTypeface(key, index: index),
              style: EditorDrawControls.lettersOf(value),
              isChecked: actions.text.typeface == key,
              onChosen: () => entities.restyle(typeface: key),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EditorLook(draw: EditorDrawLook(:labels, :glyphs, :tokens)) = look;
    final policy = actions.surface.session.entities.policy;
    final typefaces = policy.typefaces.all;
    final text = actions.text;
    // In a window they float and take no keyboard's place.
    final isKeyboardNext =
        actions.isEmojiOpen &&
        look.formOf(actions.surface) != EditorForm.window;
    Widget cell(EditorGlyph glyph, String label, VoidCallback onPressed) =>
        SizedBox(
          width: _cell,
          child: _GlyphCell(
            glyph: glyph,
            label: label,
            tokens: tokens,
            onPressed: onPressed,
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox(
            width: _cell,
            child: EditorColourButton(
              actions: actions,
              look: look,
              onPressed: onColours,
            ),
          ),
          cell(
            glyphs.ofAlign(text.align, Directionality.of(context)),
            '${labels.align}, ${labels.nameOfAlign(text.align)}',
            actions.nextAlign,
          ),
          if (policy.textStyles.length > 1)
            cell(
              glyphs.ofStyle(text.style),
              '${labels.style}, ${labels.nameOfStyle(text.style)}',
              actions.nextStyle,
            ),
          if (hasAdding) cell(glyphs.add, labels.addText, actions.addText),
          if (actions.hasEmoji)
            Builder(
              builder: (context) => cell(
                isKeyboardNext ? glyphs.keyboard : glyphs.emoji,
                isKeyboardNext ? labels.keyboard : labels.emoji,
                () => actions.toggleEmoji(context),
              ),
            ),
          const SizedBox(width: 4),
          Expanded(
            child: typefaces.length < 2
                ? const SizedBox.shrink()
                : Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Builder(
                      builder: (context) => _TypefaceButton(
                        name: labels.nameOfTypeface(
                          text.typeface,
                          index: math.max(
                            0,
                            typefaces.keys.toList().indexOf(text.typeface),
                          ),
                        ),
                        style: EditorDrawControls.lettersOf(
                          policy.typefaces.of(text.typeface),
                        ),
                        label: labels.typeface,
                        glyph: glyphs.typefaces,
                        tokens: tokens,
                        onPressed: () => _openTypefaces(context),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The name of the typeface in its own letters, in an outline.
class _TypefaceButton extends StatelessWidget {
  const _TypefaceButton({
    required this.name,
    required this.style,
    required this.label,
    required this.glyph,
    required this.tokens,
    required this.onPressed,
  });

  final String name;
  final TextStyle style;
  final String label;
  final EditorGlyph glyph;
  final EditorDrawTokens tokens;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => EditorPress(
    label: '$label, $name',
    onPressed: onPressed,
    // A finger's reach, about a pill of 32.
    child: SizedBox(
      height: 44,
      child: Center(
        widthFactor: 1,
        child: Container(
          height: 32,
          padding: const EdgeInsetsDirectional.only(start: 12, end: 7),
          decoration: BoxDecoration(
            border: Border.all(color: tokens.foreground.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(tokens.pillRadius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // As large as the pill has room for.
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                  style: DefaultTextStyle.of(context).style
                      .merge(tokens.word)
                      .merge(style)
                      .copyWith(color: tokens.foreground),
                ),
              ),
              const SizedBox(width: 4),
              EditorGlyphView(glyph, color: tokens.foreground, size: 16),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ContentRow extends StatelessWidget {
  const _ContentRow(this.actions, this.look);

  final EditorDrawActions actions;
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(draw: EditorDrawLook(:labels, :tokens)) = look;
    // One at a time: the engine drops the second request.
    final isPicking = actions.surface.session.entities.value.isPicking;
    return Row(
      children: [
        for (final (kind, label) in [
          (EditContentKind.sticker, labels.sticker),
          (EditContentKind.photo, labels.photo),
        ])
          Expanded(
            child: EditorPress(
              label: label,
              shape: const EditorPressShape.row(),
              onPressed: isPicking ? null : () => actions.pick(kind, context),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DefaultTextStyle.of(context).style
                        .merge(tokens.word)
                        .copyWith(color: tokens.foreground),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
