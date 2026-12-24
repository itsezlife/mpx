import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/column/draw_column.dart';
import 'package:mpx_editor/src/skin/draw/draw_actions.dart';
import 'package:mpx_editor/src/skin/draw/draw_controls.dart';
import 'package:mpx_editor/src/skin/draw/draw_overlay.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_draw_bars.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The controls of paint, texts and stickers: a pill with the brushes, the
/// text's look or the host's content; tabs between them in the bar; the size,
/// undo and the menu of what is selected over the picture.
class EditorDrawPanel extends EditModePanel {
  /// Creates the panel.
  const EditorDrawPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) {
    switch (look.formOf(surface)) {
      case EditorForm.column:
        return const EditPanelLayout(fillsColumn: true);
      case EditorForm.window:
        return EditPanelLayout(extent: look.tokens.barExtent);
      case EditorForm.phone:
        break;
    }
    final tokens = look.draw.tokens;
    return EditPanelLayout(
      extent: tokens.pillExtent + 2 * tokens.margin,
      margin: EdgeInsets.only(
        // Undo is away while something is typed, when room is short.
        top: surface.offersUndo && MediaQuery.viewInsetsOf(context).bottom == 0
            ? EditorDrawOverlay.topExtent
            : 0,
      ),
    );
  }

  @override
  Widget buildOverlay(BuildContext context, EditSurfaceController surface) =>
      EditorDrawOverlay(
        surface: surface,
        look: look,
        hasSize: look.formOf(surface) != EditorForm.column,
        hasTop: look.formOf(surface) == EditorForm.phone,
      );

  @override
  Widget buildControls(BuildContext context, EditSurfaceController surface) =>
      switch (look.formOf(surface)) {
        EditorForm.column => EditorDrawColumn(surface: surface, look: look),
        EditorForm.window => EditorWindowDrawControls(
          surface: surface,
          look: look,
        ),
        EditorForm.phone => EditorDrawControls(surface: surface, look: look),
      };

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) {
    // The column and the window's bar have the tabs with the rest.
    if (look.formOf(surface) != EditorForm.phone) return null;
    final actions = EditorDrawActions(surface);
    if (actions.sections.length < 2) return null;
    return ListenableBuilder(
      listenable: actions.changes,
      // All of them are seen at once: they get smaller where a large text or
      // a long language would push one out.
      builder: (context, _) => Center(
        widthFactor: 1,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final section in actions.sections)
                _Tab(
                  label: switch (section) {
                    EditorDrawSection.paint => look.labels.brush,
                    EditorDrawSection.stickers => look.labels.stickers,
                    EditorDrawSection.text => look.labels.text,
                  },
                  look: look,
                  isChosen: actions.section == section,
                  onPressed: () => actions.open(section, context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One of the rows of controls, by name; the one that is there is underlined.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.look,
    required this.isChosen,
    required this.onPressed,
  });

  static const double _line = 2;

  final String label;
  final EditorLook look;
  final bool isChosen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, draw: draw) = look;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : draw.tokens.changes;
    return EditorPress(
      label: label,
      isSelected: isChosen,
      shape: const EditorPressShape.word(),
      onPressed: onPressed,
      child: AnimatedOpacity(
        duration: duration,
        curve: draw.tokens.curve,
        opacity: isChosen ? 1 : draw.tokens.dimmed,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 44,
            minHeight: tokens.barExtent,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 3 + _line),
                    Text(
                      label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: DefaultTextStyle.of(context).style
                          .merge(tokens.barButton)
                          .copyWith(color: tokens.foreground),
                    ),
                    const SizedBox(height: 3),
                    AnimatedScale(
                      duration: duration,
                      curve: draw.tokens.curve,
                      scale: isChosen ? 1 : 0,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: tokens.foreground,
                          shape: const StadiumBorder(),
                        ),
                        child: const SizedBox(height: _line),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
