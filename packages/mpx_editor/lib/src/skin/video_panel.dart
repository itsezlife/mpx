import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// The video tools' controls, plain for now: the sound.
class EditorVideoPanel extends EditModePanel {
  /// Creates the panel.
  const EditorVideoPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) {
    final video = surface.session.video;
    if (video == null || !surface.session.brief.tools.contains(EditTool.mute)) {
      return null;
    }
    return ListenableBuilder(
      listenable: video,
      builder: (context, _) => EditorStrip(
        children: [
          EditorButton(
            label: look.labels.mute,
            tokens: look.tokens,
            isAccented: surface.hasEditsOf(surface.value.mode!),
            onPressed: video.toggleMute,
          ),
        ],
      ),
    );
  }
}
