import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_bars.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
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

  static const double _item = 56;
  static const double _plate = 44;
  static const double _side = 8;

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
              height: _plate,
              // Another tool of the open mode is its panel's to choose.
              onPressed: () {
                if (surface.value.mode != mode) surface.enter(first);
              },
            ),
          ),
      if (session.brief.hdOutput != null &&
          session.brief.tools.contains(EditTool.quality))
        EditorPhotoQuality(session: session, look: look),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final item = math.min(
          _item,
          (constraints.maxWidth - 2 * _side - 4) / items.length,
        );
        return Center(
          child: SizedBox(
            height: _plate,
            child: EditorPill(
              tokens: tokens,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final child in items)
                      SizedBox(width: item, child: child),
                  ],
                ),
              ),
            ),
          ),
        );
      },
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
    super.key,
  });

  static const double _side = 8;

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:labels, :tokens) = look;
    final hasEnds = !surface.slots.hasOwnEnd;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _side),
      child: Row(
        mainAxisAlignment: hasEnds
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.center,
        children: [
          if (hasEnds)
            EditorRoundButton(
              width: 44,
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
              width: 52,
              look: look,
              label: labels.done,
              isMain: true,
              onPressed: surface.done,
            ),
        ],
      ),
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
              width: 44,
              height: 44,
              onPressed: canUndo ? surface.undo : null,
            ),
            EditorGlyphButton(
              glyph: glyphs.redo,
              label: labels.redo,
              tokens: tokens,
              width: 44,
              height: 44,
              onPressed: canRedo ? surface.redo : null,
            ),
          ],
        );
      },
    );
  }
}
