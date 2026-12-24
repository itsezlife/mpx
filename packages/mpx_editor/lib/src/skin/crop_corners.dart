import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_entry.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_policy.dart';

/// The choice of the corners a picture is cut to, in a menu on the control
/// that [builder] makes. There is one where the crop offers corners
/// ([isOffered]).
class EditorCropCorners extends StatelessWidget {
  /// Creates the choice.
  const EditorCropCorners({
    required this.surface,
    required this.look,
    required this.builder,
    super.key,
  });

  /// The editor.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// Makes the control, which opens the menu.
  final Widget Function(VoidCallback open) builder;

  /// Whether [surface] has corners to choose.
  static bool isOffered(EditSurfaceController surface) =>
      surface.session.crop.cornerRadii.isNotEmpty;

  void _open(BuildContext context) {
    final session = surface.session;
    final EditorLook(:labels, :draw) = look;
    unawaited(
      EditorMenu.show(
        context,
        popups: surface.popups,
        label: labels.corners,
        back: draw.labels.back,
        policy:
            draw.menu ??
            EditorMenuPolicy.forEnvironment(surface.policy.environment),
        tokens: draw.popover,
        listenable: session.settings,
        entries: () => [
          if (look.formOf(surface) == EditorForm.window) ...[
            EditorMenuEntry$Text(labels.cornersHint),
            const EditorMenuEntry$Separator(),
          ],
          for (final radius in session.crop.cornerRadii)
            EditorMenuEntry$Item(
              label: labels.nameOfCorners(radius),
              isChecked: session.settings.value.cornerRadius == radius,
              onChosen: () => session.setCornerRadius(radius),
            ),
        ],
      ),
    );
  }

  // The menu stands on the control, not on what holds it.
  @override
  Widget build(BuildContext context) =>
      Builder(builder: (context) => builder(() => _open(context)));
}
