import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_bars.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_end_slot.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The tools at the top of the column of a wide window. They stay while one of
/// them is open, which has a mark.
class EditorColumnTools extends StatelessWidget {
  /// The tools of [surface].
  const EditorColumnTools({
    required this.surface,
    required this.look,
    required this.modes,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The modes to show, of those the item has tools for.
  final List<EditMode> modes;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final EditSurfaceController(:session) = surface;
    final open = surface.value.mode;
    final items = [
      for (final mode in modes)
        if (surface.toolsOf(mode) case [final first, ...])
          _Marked(
            isMarked: mode == open,
            color: tokens.column.chosen,
            child: EditorGlyphButton(
              glyph: glyphs.of(first),
              label: labels.nameOf(first),
              tokens: tokens,
              isAccented: surface.hasEditsOf(mode),
              isOpen: mode == open,
              width: double.infinity,
              height: tokens.column.button,
              // Another tool of the open mode is its panel's to choose.
              onPressed: () {
                if (surface.value.mode != mode) surface.enter(first);
              },
            ),
          ),
      if (session.brief.hdOutput != null &&
          session.brief.tools.contains(EditTool.quality))
        EditorToolRow.qualityOf(session, look),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: tokens.column.edge),
      child: EditorToolPlate(tokens: tokens, items: items),
    );
  }
}

class _Marked extends StatelessWidget {
  const _Marked({
    required this.isMarked,
    required this.color,
    required this.child,
  });

  final bool isMarked;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: isMarked ? color : color.withValues(alpha: 0),
        shape: const StadiumBorder(),
      ),
      child: child,
    ),
  );
}

/// What closes and finishes the edit at the foot of the column, with undo
/// between where it is offered outside of the tools.
class EditorColumnEnds extends StatelessWidget {
  /// The ends of the edit on [surface].
  const EditorColumnEnds({
    required this.surface,
    required this.look,
    this.end,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The host's button beside the one that finishes; see [EditorEndSlot].
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:labels, :tokens) = look;
    final hasEnds = !surface.slots.hasOwnEnd;
    final ends = Row(
      mainAxisAlignment: hasEnds
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.center,
      children: [
        if (hasEnds)
          EditorRoundButton(
            width: tokens.column.button,
            height: tokens.column.button,
            look: look,
            label: labels.cancel,
            onPressed: surface.close,
          ),
        if (surface.offersUndo)
          EditorPill(
            tokens: tokens,
            child: EditorUndo(surface: surface, look: look),
          ),
        if (hasEnds)
          EditorRoundButton(
            width: tokens.column.mainButton,
            height: tokens.column.button,
            look: look,
            label: labels.done,
            isMain: true,
            onPressed: surface.done,
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: tokens.column.edge),
      child: switch (end) {
        null => ends,
        final end => Row(
          children: [
            Expanded(child: ends),
            SizedBox(width: tokens.column.edge),
            end,
          ],
        ),
      },
    );
  }
}

/// A step back, and forth.
class EditorUndo extends StatelessWidget {
  /// The buttons of [surface].
  const EditorUndo({required this.surface, required this.look, super.key});

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels, :glyphs) = look;
    return ListenableBuilder(
      listenable: Listenable.merge([surface, surface.session]),
      builder: (context, _) {
        final (canUndo, canRedo) = switch (surface.session.value) {
          EditSessionState$Editing(:final canUndo, :final canRedo) => (
            canUndo,
            canRedo,
          ),
          _ => (false, false),
        };
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EditorGlyphButton(
              glyph: glyphs.undo,
              label: labels.undo,
              tokens: tokens,
              width: tokens.column.button,
              height: tokens.column.button,
              onPressed: canUndo ? surface.undo : null,
            ),
            EditorGlyphButton(
              glyph: glyphs.redo,
              label: labels.redo,
              tokens: tokens,
              width: tokens.column.button,
              height: tokens.column.button,
              onPressed: canRedo ? surface.redo : null,
            ),
          ],
        );
      },
    );
  }
}
