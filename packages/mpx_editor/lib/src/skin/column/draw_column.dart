import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/adjust/adjust.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/column/column_parts.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_colour.dart';
import 'package:mpx_editor/src/skin/draw/draw_controls.dart';
import 'package:mpx_editor/src/skin/draw/draw_look.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_slider.dart';

/// The drawing's controls in the column of a wide window: all that is behind a
/// menu in a narrow one lies open.
class EditorDrawColumn extends StatelessWidget {
  /// The controls of [surface].
  const EditorDrawColumn({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final actions = EditorDrawActions(surface);
    return ListenableBuilder(
      listenable: actions.changes,
      builder: (context, _) {
        final EditorDrawActions(:sections, :section) = actions;
        return EditorColumn(
          look: look,
          scrollKey: section,
          tabs: sections.length < 2
              ? null
              : EditorTabs(
                  look: look,
                  tabs: [
                    for (final tab in sections)
                      (
                        label: switch (tab) {
                          EditorDrawSection.paint => look.labels.brush,
                          EditorDrawSection.stickers => look.labels.stickers,
                          EditorDrawSection.text => look.labels.text,
                        },
                        glyph: null,
                        isOn: tab == section,
                        onPressed: () => actions.open(tab, context),
                      ),
                  ],
                ),
          children: switch (section) {
            EditorDrawSection.paint => _paint(actions),
            EditorDrawSection.text => _text(context, actions),
            EditorDrawSection.stickers => _content(context, actions),
          },
        );
      },
    );
  }

  List<Widget> _paint(EditorDrawActions actions) {
    final paint = surface.session.paint;
    final EditorDrawLook(:labels, :glyphs) = look.draw;
    final state = paint.value;
    return [
      _Colours(actions: actions, look: look),
      _Size(actions: actions, look: look),
      _Sample(actions: actions, look: look),
      if (actions.hasBrushes)
        EditorColumnPart(
          look: look,
          child: EditorCells(
            columns: 2,
            children: [
              for (final brush in paint.brushes)
                EditorCell(
                  look: look,
                  glyph: glyphs.ofBrush(brush),
                  label: labels.nameOfBrush(brush),
                  isOn: actions.brush == brush,
                  onPressed: () => actions.takeBrush(brush),
                ),
            ],
          ),
        ),
      if (actions.hasShapes)
        EditorColumnPart(
          look: look,
          title: look.labels.shapes,
          child: Column(
            spacing: 8,
            children: [
              EditorCells(
                columns: EditorDrawControls.shapes.length,
                children: [
                  for (final kind in EditorDrawControls.shapes)
                    EditorCell(
                      look: look,
                      glyph: glyphs.ofShape(kind, isFilled: state.fillsShapes),
                      label: labels.nameOfShape(kind),
                      hasName: false,
                      isOn: actions.shape == kind,
                      onPressed: () => actions.takeShape(kind),
                    ),
                ],
              ),
              EditorCells(
                columns: 3,
                children: [
                  EditorCell(
                    look: look,
                    label: labels.filled,
                    isOn: state.fillsShapes,
                    onPressed: () =>
                        paint.setFillsShapes(fills: !paint.value.fillsShapes),
                  ),
                  if (paint.policy.duplicate != null)
                    EditorCell(
                      look: look,
                      label: labels.duplicate,
                      onPressed: state.shape == null
                          ? null
                          : paint.duplicateShape,
                    ),
                  EditorCell(
                    look: look,
                    label: labels.delete,
                    onPressed: state.shape == null ? null : paint.removeShape,
                  ),
                ],
              ),
            ],
          ),
        ),
      EditorColumnPart(
        look: look,
        child: EditorCell(
          look: look,
          label: labels.clear,
          onPressed: state.paint == null ? null : paint.clear,
        ),
      ),
    ];
  }

  List<Widget> _text(BuildContext context, EditorDrawActions actions) {
    final entities = surface.session.entities;
    final EditorDrawLook(:labels, :glyphs) = look.draw;
    final EntitiesPolicy(:textStyles, :typefaces) = entities.policy;
    final text = actions.text;
    return [
      EditorColumnPart(
        look: look,
        child: EditorCells(
          columns: actions.hasEmoji ? 2 : 1,
          children: [
            EditorCell(
              look: look,
              glyph: glyphs.add,
              label: labels.addText,
              onPressed: actions.addText,
            ),
            if (actions.hasEmoji)
              Builder(
                builder: (context) => EditorCell(
                  look: look,
                  glyph: glyphs.emoji,
                  label: labels.emoji,
                  isOn: actions.isEmojiOpen,
                  onPressed: () => actions.toggleEmoji(context),
                ),
              ),
          ],
        ),
      ),
      _Colours(actions: actions, look: look),
      _Size(actions: actions, look: look),
      EditorColumnPart(
        look: look,
        title: labels.align,
        child: EditorCells(
          columns: EntityTextAlign.values.length,
          children: [
            for (final align in EntityTextAlign.values)
              EditorCell(
                look: look,
                glyph: glyphs.ofAlign(align, Directionality.of(context)),
                label: labels.nameOfAlign(align),
                hasName: false,
                isOn: text.align == align,
                onPressed: () => entities.restyle(align: align),
              ),
          ],
        ),
      ),
      if (textStyles.length > 1)
        EditorColumnPart(
          look: look,
          title: labels.style,
          child: EditorCells(
            columns: textStyles.length,
            children: [
              for (final style in textStyles)
                EditorCell(
                  look: look,
                  glyph: glyphs.ofStyle(style),
                  label: labels.nameOfStyle(style),
                  hasName: false,
                  isOn: text.style == style,
                  onPressed: () => entities.restyle(style: style),
                ),
            ],
          ),
        ),
      if (typefaces.all.length > 1)
        EditorColumnPart(
          look: look,
          title: labels.typeface,
          child: EditorCells(
            columns: 2,
            children: [
              for (final (index, MapEntry(:key, :value))
                  in typefaces.all.entries.indexed)
                EditorCell(
                  look: look,
                  label: labels.nameOfTypeface(key, index: index),
                  style: EditorDrawControls.lettersOf(value),
                  isOn: text.typeface == key,
                  onPressed: () => entities.restyle(typeface: key),
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _content(BuildContext context, EditorDrawActions actions) {
    final labels = look.draw.labels;
    // One at a time: the engine drops the second request.
    final isPicking = surface.session.entities.value.isPicking;
    return [
      EditorColumnPart(
        look: look,
        child: EditorCells(
          columns: 2,
          children: [
            for (final (kind, label) in [
              (EditContentKind.sticker, labels.sticker),
              (EditContentKind.photo, labels.photo),
            ])
              EditorCell(
                look: look,
                label: label,
                onPressed: isPicking ? null : () => actions.pick(kind, context),
              ),
          ],
        ),
      ),
    ];
  }
}

/// The colours one click away, and the way to all of them. They stay where
/// they are for a tool that has none.
class _Colours extends StatelessWidget {
  const _Colours({required this.actions, required this.look});

  final EditorDrawActions actions;
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final colour = actions.colour;
    final isOff = colour == null;
    return IgnorePointer(
      ignoring: isOff,
      child: ExcludeFocus(
        excluding: isOff,
        child: ExcludeSemantics(
          excluding: isOff,
          child: AnimatedOpacity(
            duration: look.draw.tokens.fades,
            opacity: isOff ? 0.3 : 1,
            child: EditorColumnPart(
              look: look,
              title: look.draw.labels.colour,
              end: EditorAllColoursButton(actions: actions, look: look),
              child: Center(
                child: ColorLine(
                  palette: actions.surface.palette,
                  color: colour ?? const EditColor(0x00000000),
                  tokens: look.colourTokens,
                  labels: look.colours,
                  onPicked: actions.setColour,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The size of the brush or the text.
class _Size extends StatefulWidget {
  const _Size({required this.actions, required this.look});

  final EditorDrawActions actions;
  final EditorLook look;

  @override
  State<_Size> createState() => _SizeState();
}

class _SizeState extends State<_Size> {
  // While it is dragged: where it was, and where it is.
  double? _before;
  double _now = 0;

  void _set(double size, {required bool isDone}) {
    final actions = widget.actions;
    // The slider lets go after it was taken away, with the surface at times.
    if (actions.surface.isOver) return;
    _now = size.clamp(0, 1);
    actions.setSize(_now, isDone: isDone);
  }

  late AdjustTrack _track;

  double _sizeAt(double position) =>
      (position - _track.start) / (_track.end - _track.start);

  void _end(double size) {
    if (_before == null) return;
    _before = null;
    _set(size, isDone: true);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.actions.size ?? 0;
    return EditorSlider(
      look: widget.look,
      label: widget.look.draw.labels.size,
      number: (size * 100).round(),
      grip: AdjustGrip.jump,
      hasReadout: false,
      hasSign: false,
      thumbOf: (track) => track.start + (track.end - track.start) * size,
      onDown: (pointer, position, track) {
        if (track.end == track.start) return false;
        _track = track;
        _before = size;
        _set(_sizeAt(position), isDone: false);
        return true;
      },
      onMove: (pointer, position) => _set(_sizeAt(position), isDone: false),
      onUp: (_) => _end(_now),
      onCancel: (_) => _end(_before ?? _now),
      onStep: (direction) => _set(size + direction / 10, isDone: true),
    );
  }
}

/// A line of the brush, as wide as it is on the screen.
class _Sample extends StatelessWidget {
  const _Sample({required this.actions, required this.look});

  static const double _extent = 44;

  final EditorDrawActions actions;
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final view = actions.surface.canvas?.view;
    if (view == null) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: SizedBox(
        height: _extent,
        child: ValueListenableBuilder(
          valueListenable: view,
          builder: (context, _, _) => CustomPaint(
            painter: _SamplePainter(
              width: actions.brushWidth ?? 0,
              color: Color(
                actions.colour?.argb ??
                    look.tokens.foreground.withValues(alpha: 0.4).toARGB32(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SamplePainter extends CustomPainter {
  const _SamplePainter({required this.width, required this.color});

  final double width;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (width <= 0) return;
    final wide = width.clamp(1.0, size.height);
    final (y, reach) = (size.height / 2, size.width / 4);
    canvas.drawLine(
      Offset(size.width / 2 - reach, y),
      Offset(size.width / 2 + reach, y),
      Paint()
        ..color = color
        ..strokeCap = StrokeCap.round
        ..strokeWidth = wide,
    );
  }

  @override
  bool shouldRepaint(_SamplePainter oldDelegate) =>
      oldDelegate.width != width || oldDelegate.color != color;
}
