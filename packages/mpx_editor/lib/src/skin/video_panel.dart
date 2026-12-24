import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/video/video_controls.dart';

/// The video tools where the editor has a surface of its own: the quick
/// controls over the bar, and in it what will be sent.
class EditorVideoPanel extends EditModePanel {
  /// Creates the panel.
  const EditorVideoPanel(this.look);

  /// The look.
  final EditorLook look;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => EditPanelLayout(extent: EditorVideoControls.extentOf(look));

  @override
  Widget? buildControls(BuildContext context, EditSurfaceController surface) =>
      switch (surface.videoControls) {
        final controls? => EditorVideoControls(controls: controls, look: look),
        null => null,
      };

  @override
  Widget? buildActions(BuildContext context, EditSurfaceController surface) {
    final video = surface.session.video;
    if (video == null) return null;
    return ListenableBuilder(
      listenable: video,
      builder: (context, _) => EditorWord(
        look.labels.describeVideo(video.value.output),
        style: look.tokens.small.copyWith(color: look.tokens.foreground),
      ),
    );
  }
}
