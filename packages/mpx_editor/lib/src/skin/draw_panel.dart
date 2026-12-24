import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The controls of paint, texts and stickers, plain for now: a row of tools
/// and a row of colours, the box around what is selected, undo and redo in
/// the bar.
class EditorDrawPanel extends EditModePanel {
  /// Creates the panel.
  const EditorDrawPanel(this.look);

  static const List<EditColor> _colours = [
    EditColor(0xFFFFFFFF),
    EditColor(0xFF000000),
    EditColor(0xFFFF453A),
    EditColor(0xFFFF9F0A),
    EditColor(0xFFFFD60A),
    EditColor(0xFF30D158),
    EditColor(0xFF1A9CFF),
    EditColor(0xFFBF5AF2),
  ];

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => const EditPanelLayout(extent: 88);

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) {
    final session = surface.session;
    final entities = session.entities;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _EntityPainter(entities, look.tokens.foreground),
          ),
        ),
        EntityTextField(
          controller: entities,
          content: RenderContent(
            entityPicture: session.entityPicture,
            typefaces: entities.policy.typefaces,
          ),
          hint: look.labels.text,
        ),
      ],
    );
  }

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) {
    if (!surface.offersUndo) return null;
    final EditorLook(:labels, :tokens) = look;
    return EditorStrip(
      children: [
        EditorButton(
          label: labels.undo,
          tokens: tokens,
          onPressed: surface.undo,
        ),
        EditorButton(
          label: labels.redo,
          tokens: tokens,
          onPressed: surface.redo,
        ),
      ],
    );
  }

  @override
  Widget buildControls(BuildContext context, EditSurfaceController surface) {
    final EditSurfaceController(:session, :slots) = surface;
    final paint = session.paint;
    final entities = session.entities;
    final EditorLook(:labels, :tokens) = look;
    final tools = session.brief.tools;
    final tool = surface.value.tool;

    // A tool of the same mode is there at once, or not at all.
    void inTool(EditTool tool, VoidCallback act) {
      if (surface.enter(tool)) act();
    }

    return ColoredBox(
      color: tokens.barFill,
      child: ListenableBuilder(
        listenable: Listenable.merge([paint, entities]),
        builder: (context, _) => Column(
          children: [
            Expanded(
              child: EditorStrip(
                children: [
                  if (tools.contains(EditTool.brush))
                    for (final brush in PaintController.brushes)
                      EditorButton(
                        label: brush.name,
                        tokens: tokens,
                        isOn:
                            tool == EditTool.brush &&
                            paint.value.brush == brush,
                        onPressed: () =>
                            inTool(EditTool.brush, () => paint.setBrush(brush)),
                      ),
                  if (tools.contains(EditTool.shapes))
                    EditorButton(
                      label: labels.shapes,
                      tokens: tokens,
                      isOn: tool == EditTool.shapes,
                      onPressed: () => inTool(
                        EditTool.shapes,
                        () => paint.addShape(PaintShapeKind.rectangle),
                      ),
                    ),
                  if (tools.contains(EditTool.text))
                    EditorButton(
                      label: labels.text,
                      tokens: tokens,
                      isOn: tool == EditTool.text,
                      onPressed: () => inTool(EditTool.text, entities.addText),
                    ),
                  if (tools.contains(EditTool.stickers) &&
                      slots.pickEntity != null)
                    EditorButton(
                      label: labels.stickers,
                      tokens: tokens,
                      isOn: tool == EditTool.stickers,
                      onPressed: () => inTool(
                        EditTool.stickers,
                        () => unawaited(
                          surface.pickEntity(context, EditContentKind.sticker),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: EditorStrip(
                children: [
                  for (final colour in _colours)
                    _Colour(
                      colour: colour,
                      isOn: switch (tool) {
                        EditTool.text ||
                        EditTool.stickers => entities.look.color == colour,
                        _ => paint.value.tool.color == colour,
                      },
                      look: look,
                      onPick: () => switch (surface.value.tool) {
                        EditTool.text ||
                        EditTool.stickers => entities.restyle(color: colour),
                        _ => paint.setColor(colour),
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Colour extends StatelessWidget {
  const _Colour({
    required this.colour,
    required this.isOn,
    required this.look,
    required this.onPick,
  });

  final EditColor colour;
  final bool isOn;
  final EditorLook look;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: isOn,
    child: InkResponse(
      onTap: onPick,
      radius: 20,
      child: SizedBox.square(
        dimension: 40,
        child: Center(
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color(colour.argb),
              border: Border.all(
                color: isOn ? look.tokens.accent : look.tokens.foreground,
                width: isOn ? 3 : 1,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The box and the two handles of the selected entity.
class _EntityPainter extends CustomPainter {
  _EntityPainter(this.entities, this.color) : super(repaint: entities.scene);

  final EntitiesController entities;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = entities.scene.value?.selection;
    if (box == null) return;
    final frame = box.frame.shift(-box.center);
    canvas
      ..save()
      ..translate(box.center.dx, box.center.dy)
      ..rotate(box.degrees * math.pi / 180)
      ..drawRRect(
        RRect.fromRectAndRadius(frame, const Radius.circular(8)),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      )
      ..restore()
      ..drawCircle(box.leftHandle, 5, Paint()..color = color)
      ..drawCircle(box.rightHandle, 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_EntityPainter oldDelegate) =>
      oldDelegate.entities != entities || oldDelegate.color != color;
}
