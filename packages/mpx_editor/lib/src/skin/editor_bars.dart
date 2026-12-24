import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The row outside of the tools: closes, enters each mode the item has, sets
/// what goes beside the edit, finishes.
class EditorToolRow extends StatelessWidget {
  /// The row of [surface].
  const EditorToolRow({
    required this.surface,
    required this.look,
    this.modes = EditMode.values,
    this.homeActions,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The modes to show, of those the item has tools for.
  final List<EditMode> modes;

  /// What the tool the surface rests in offers here.
  final Widget? homeActions;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    final EditSurfaceController(:session, :slots, :home) = surface;
    final homeMode = home == null ? null : EditMode.of(home);
    return Material(
      color: tokens.barFill,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (!slots.hasOwnEnd)
              EditorButton(
                label: labels.cancel,
                tokens: tokens,
                padding: 16,
                onPressed: surface.close,
              ),
            Expanded(
              child: EditorStrip(
                children: [
                  ?homeActions,
                  for (final mode in modes)
                    if (surface.toolsOf(mode) case [
                      final first,
                      ...,
                    ] when mode != homeMode)
                      EditorButton(
                        label: labels.nameOf(first),
                        tokens: tokens,
                        isAccented: surface.hasEditsOf(mode),
                        onPressed: () => surface.enter(first),
                      ),
                  if (session.brief.hdOutput != null &&
                      session.brief.tools.contains(EditTool.quality))
                    ValueListenableBuilder(
                      valueListenable: session.settings,
                      builder: (context, settings, _) => EditorButton(
                        label: labels.photoHd,
                        tokens: tokens,
                        isOn: settings.photoHd,
                        onPressed: () =>
                            session.setPhotoHd(photoHd: !settings.photoHd),
                      ),
                    ),
                ],
              ),
            ),
            if (!slots.hasOwnEnd)
              EditorButton(
                label: labels.done,
                tokens: tokens,
                padding: 16,
                isAccented: true,
                onPressed: surface.done,
              ),
          ],
        ),
      ),
    );
  }
}

/// The bar of an open tool: drops what was done in it, or keeps it.
class EditorModeBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorModeBar({
    required this.surface,
    required this.look,
    this.actions,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// Between the two.
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    return Material(
      color: tokens.barFill,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            EditorButton(
              label: labels.cancel,
              tokens: tokens,
              padding: 20,
              onPressed: surface.cancel,
            ),
            Expanded(child: actions ?? const SizedBox.shrink()),
            EditorButton(
              label: labels.done,
              tokens: tokens,
              padding: 20,
              isAccented: true,
              onPressed: surface.accept,
            ),
          ],
        ),
      ),
    );
  }
}
