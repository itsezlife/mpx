import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_bars.dart';
import 'package:mpx_editor/src/skin/editor_end_slot.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';

/// The bar of a window outside of the tools, where the surface rests in none:
/// closes, enters each mode the item has, finishes.
class EditorWindowToolBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorWindowToolBar({
    required this.surface,
    required this.look,
    required this.modes,
    this.end,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The modes to show, of those the item has tools for.
  final List<EditMode> modes;

  /// The host's button beside the one that finishes; see [EditorEndSlot].
  final Widget? end;

  /// What enters [modes] and sets the photo's quality, for a bar of
  /// [surface]: the drawing first. The mode the surface rests in is left out.
  static List<Widget> toolsOf(
    EditSurfaceController surface, {
    required EditorLook look,
    required List<EditMode> modes,
  }) {
    final EditSurfaceController(:session, :home) = surface;
    final homeMode = home == null ? null : EditMode.of(home);
    return [
      for (final mode in [
        if (modes.contains(EditMode.draw)) EditMode.draw,
        ...modes.where((mode) => mode != EditMode.draw),
      ])
        if (surface.toolsOf(mode) case [final first, ...] when mode != homeMode)
          EditorWindowGlyph(
            key: ValueKey(mode),
            glyph: look.glyphs.of(first),
            label: look.labels.nameOf(first),
            look: look,
            onPressed: () => surface.enter(first),
          ),
      // A video has its quality steps.
      if (session.video == null &&
          session.brief.hdOutput != null &&
          session.brief.tools.contains(EditTool.quality))
        SizedBox(
          width: look.tokens.window.button,
          child: EditorToolRow.qualityOf(session, look),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => EditorWindowEnds(
    surface: surface,
    look: look,
    end: end,
    children: toolsOf(surface, look: look, modes: modes),
  );
}

/// The bar of an open tool in a window: drops what was done in it, or keeps
/// it, with the panel's [actions] between.
class EditorWindowModeBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorWindowModeBar({
    required this.surface,
    required this.look,
    this.actions,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// Between the two words.
  final Widget? actions;

  @override
  Widget build(BuildContext context) =>
      EditorWindowEnds(surface: surface, look: look, children: [?actions]);
}

/// A bar with the two words that leave what is open around [children]: the
/// tool, or the editor where the surface rests. A host whose own bars finish
/// the edit (`EditSlots.hasOwnEnd`) has them in a tool only.
class EditorWindowEnds extends StatelessWidget {
  /// Puts [children] between the words.
  const EditorWindowEnds({
    required this.surface,
    required this.look,
    required this.children,
    this.end,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// What is between them.
  final List<Widget> children;

  /// The host's button beside the one that finishes; see [EditorEndSlot].
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:labels) = look;
    final EditSurfaceState(:tool, :isHome) = surface.value;
    final isInTool = tool != null && !isHome;
    final hasWords = isInTool || !surface.slots.hasOwnEnd;
    return EditorWindowBar(
      look: look,
      children: [
        if (hasWords)
          EditorWindowWord(
            label: labels.cancel,
            look: look,
            onPressed: isInTool ? surface.cancel : surface.close,
          ),
        ...children,
        ?end,
        if (hasWords)
          EditorWindowWord(
            label: labels.done,
            look: look,
            isMain: true,
            onPressed: isInTool ? surface.accept : surface.done,
          ),
      ],
    );
  }
}
