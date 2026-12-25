import 'package:flutter/material.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_colour.dart';
import 'package:mpx_editor/src/skin/draw/draw_controls.dart';
import 'package:mpx_editor/src/skin/editor_glyph.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';
import 'package:mpx_editor/src/skin/window/window_tool_bar.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The upper bar of the drawing in a window: undo, the brushes or the look of
/// a text, redo.
class EditorWindowDrawControls extends StatelessWidget {
  /// The bar of [surface].
  const EditorWindowDrawControls({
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
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final EditSurfaceController(:session) = surface;
    final actions = EditorDrawActions(surface);
    return EditorWindowPlate(
      look: look,
      child: ListenableBuilder(
        listenable: Listenable.merge([actions.changes, session]),
        builder: (context, _) {
          final (canUndo, canRedo) = switch (session.value) {
            EditSessionState$Editing(:final canUndo, :final canRedo) => (
              canUndo,
              canRedo,
            ),
            _ => (false, false),
          };
          return Row(
            children: [
              if (surface.offersUndo)
                EditorWindowGlyph(
                  glyph: glyphs.undo,
                  label: labels.undo,
                  look: look,
                  size: tokens.window.undoGlyph,
                  onPressed: canUndo ? surface.undo : null,
                ),
              Expanded(
                child: actions.isChoosingColour
                    ? EditorWindowColours(actions: actions, look: look)
                    : EditorDrawRow(
                        actions: actions,
                        look: look,
                        hasAdding: false,
                        onColours: surface.openColours,
                      ),
              ),
              if (surface.offersUndo)
                EditorWindowGlyph(
                  glyph: glyphs.redo,
                  label: labels.redo,
                  look: look,
                  size: tokens.window.undoGlyph,
                  onPressed: canRedo ? surface.redo : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The colours in the place of the brushes: one row, and a plus for all of
/// them in a box. A colour that is taken gives the place back.
class EditorWindowColours extends StatelessWidget {
  /// The colours of [actions].
  const EditorWindowColours({
    required this.actions,
    required this.look,
    super.key,
  });

  /// What it sets.
  final EditorDrawActions actions;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:draw, :colourTokens) = look;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: switch (actions.colour) {
            final colour? => ColorLine.single(
              palette: actions.surface.palette,
              color: colour,
              tokens: colourTokens,
              labels: look.colours,
              onPicked: actions.takeColour,
            ),
            null => const SizedBox.shrink(),
          },
        ),
        EditorPress(
          label: look.labels.allColours,
          shape: EditorPressShape.circle(colourTokens.swatch / 2),
          onPressed: () {
            EditorAllColoursButton.open(
              context,
              actions: actions,
              look: look,
            ).ignore();
            actions.surface.closeColours();
          },
          child: SizedBox(
            width: colourTokens.swatch,
            height: look.tokens.barExtent,
            child: Center(
              child: EditorGlyphView(
                draw.glyphs.add,
                color: draw.tokens.foreground,
                size: draw.tokens.glyph,
                isOn: true,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The lower bar of the drawing in a window: the brushes, the host's stickers,
/// a text and the shapes between the two words that leave the tool. What is
/// worked with is in the accent.
class EditorWindowDrawBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorWindowDrawBar({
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
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final actions = EditorDrawActions(surface);
    final small = tokens.window.drawGlyph;
    return ListenableBuilder(
      listenable: actions.changes,
      builder: (context, _) {
        final EditorDrawActions(:section, :sections, :shape) = actions;
        final isPainting = section == EditorDrawSection.paint;
        return EditorWindowEnds(
          surface: surface,
          look: look,
          children: [
            if (actions.hasBrushes)
              EditorWindowGlyph(
                glyph: glyphs.brush,
                label: labels.brush,
                look: look,
                isOn: isPainting && shape == null,
                onPressed: () =>
                    actions.takeBrush(surface.session.paint.value.brush),
              ),
            if (sections.contains(EditorDrawSection.stickers))
              Builder(
                builder: (context) => EditorWindowGlyph(
                  glyph: glyphs.stickers,
                  label: labels.stickers,
                  look: look,
                  size: small,
                  isOn: section == EditorDrawSection.stickers,
                  onPressed: () =>
                      actions.open(EditorDrawSection.stickers, context),
                ),
              ),
            if (sections.contains(EditorDrawSection.text))
              EditorWindowGlyph(
                glyph: glyphs.text,
                label: labels.text,
                look: look,
                size: small,
                isOn: section == EditorDrawSection.text,
                onPressed: actions.addText,
              ),
            if (actions.hasShapes)
              Builder(
                builder: (context) => EditorWindowGlyph(
                  glyph: glyphs.shapes,
                  label: labels.shapes,
                  look: look,
                  size: small,
                  isOn: isPainting && shape != null,
                  // Pressed again it is put away, as long as none is drawn.
                  onPressed: () {
                    if (actions.putShapeAway()) return;
                    EditorDrawControls.openShapes(
                      context,
                      actions: actions,
                      look: look,
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
