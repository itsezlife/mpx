import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/paint/paint.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The controls of paint, texts and stickers, plain for now: a row of tools
/// and a row of colours, the box around what is selected, undo and redo in
/// the bar.
class EditorDrawPanel extends EditModePanel {
  /// Creates the panel.
  const EditorDrawPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => const EditPanelLayout(extent: 92);

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) {
    final session = surface.session;
    final entities = session.entities;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _ShapePainter(
              session.paint,
              look.tokens.foreground,
              look.tokens.accent,
            ),
            foregroundPainter: _EntityPainter(entities, look.tokens.foreground),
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
        builder: (context, _) {
          // The blur brush and the eraser have no colour.
          final hasColour =
              tool != EditTool.brush || paint.value.brush.usesColor;
          return Column(
            children: [
              Expanded(
                child: EditorStrip(
                  children: [
                    if (tools.contains(EditTool.brush))
                      for (final brush in paint.brushes)
                        EditorButton(
                          label: brush.name,
                          tokens: tokens,
                          isOn:
                              tool == EditTool.brush &&
                              paint.value.brush == brush,
                          onPressed: () => inTool(
                            EditTool.brush,
                            () => paint.setBrush(brush),
                          ),
                        ),
                    if (tools.contains(EditTool.shapes))
                      EditorButton(
                        label: labels.shapes,
                        tokens: tokens,
                        isOn: tool == EditTool.shapes,
                        onPressed: () => inTool(
                          EditTool.shapes,
                          () => paint.chooseShape(PaintShapeKind.rectangle),
                        ),
                      ),
                    if (tools.contains(EditTool.text))
                      EditorButton(
                        label: labels.text,
                        tokens: tokens,
                        isOn: tool == EditTool.text,
                        onPressed: () =>
                            inTool(EditTool.text, entities.addText),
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
                            surface.pickEntity(
                              context,
                              EditContentKind.sticker,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 44,
                child: hasColour
                    ? _ColourRow(surface: surface, look: look)
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The colours of the brush, or of the text, with a way to all of them.
class _ColourRow extends StatelessWidget {
  const _ColourRow({required this.surface, required this.look});

  final EditSurfaceController surface;
  final EditorLook look;

  bool get _isText => switch (surface.value.tool) {
    EditTool.text || EditTool.stickers => true,
    _ => false,
  };

  EditColor get _colour => _isText
      ? surface.session.entities.look.color
      : surface.session.paint.value.tool.color;

  void _set(EditColor colour, {bool isDone = true}) {
    if (!_isText) {
      surface.session.paint.setColor(colour, isDone: isDone);
    } else if (isDone) {
      surface.session.entities.restyle(color: colour);
    }
  }

  void _take(EditColor colour) {
    _set(colour);
    surface.palette.take(colour);
  }

  Future<void> _pick(BuildContext context) async {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final pick = await ColorPickerSheet.show(
      context,
      color: _colour,
      hasEyedropper: surface.session.preview != null,
      labels: look.colours,
      onChanged: (colour) => _set(colour, isDone: false),
    );
    switch (pick) {
      case ColorPick$Color(:final color):
        _take(color);
      case ColorPick$Eyedropper():
        final colour = await surface.takeColour(pixelRatio: pixelRatio);
        if (colour != null) _take(colour);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: ColorLine(
            palette: surface.palette,
            color: _colour,
            onPicked: _set,
            columns: 14,
            labels: look.colours,
          ),
        ),
        EditorPress(
          label: look.labels.allColours,
          onPressed: () => unawaited(_pick(context)),
          child: SizedBox.square(
            dimension: 40,
            child: Center(
              child: SizedBox.square(
                dimension: 24,
                child: CustomPaint(
                  painter: _WheelPainter(look.tokens.foreground),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// All hues in a circle.
class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.outline);

  static const SweepGradient _hues = SweepGradient(
    colors: [
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
      Color(0xFFFF0000),
    ],
  );

  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final place = Offset.zero & size;
    canvas
      ..drawOval(place, Paint()..shader = _hues.createShader(place))
      ..drawOval(
        place.deflate(0.5),
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.outline != outline;
}

/// The marks of the selected shape and what holds it.
class _ShapePainter extends CustomPainter {
  _ShapePainter(this.controller, this.color, this.guide)
    : super(repaint: Listenable.merge([controller.handles, controller.guides]));

  final PaintController controller;
  final Color color;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    for (final PaintGuideLine(:from, :to) in controller.guides.value) {
      canvas.drawLine(from, to, Paint()..color = guide);
    }
    for (final place in controller.handles.value.values) {
      canvas
        ..drawCircle(place, 6, Paint()..color = color)
        ..drawCircle(place, 4, Paint()..color = guide);
    }
  }

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      oldDelegate.controller != controller ||
      oldDelegate.color != color ||
      oldDelegate.guide != guide;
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
