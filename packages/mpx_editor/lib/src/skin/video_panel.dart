import 'package:flutter/material.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/video/video_controls.dart';
import 'package:mpx_editor/src/skin/window/window_video_controls.dart';
import 'package:mpx_editor/src/skin/window/window_video_picture.dart';

/// The video tools where the editor has a surface of its own: the quick
/// controls over the bar, and in it what will be sent. A window has its own
/// controls, which say that themselves.
class EditorVideoPanel extends EditModePanel {
  /// Creates the panel.
  const EditorVideoPanel(this.look);

  /// The look.
  final EditorLook look;

  bool _isWindow(EditSurfaceController surface) =>
      look.formOf(surface) == EditorForm.window;

  @override
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => EditPanelLayout(
    extent: _isWindow(surface)
        ? EditorWindowVideoControls.extentOf(surface, look)
        : EditorVideoControls.extentOf(look),
  );

  @override
  Widget? buildOverlay(BuildContext context, EditSurfaceController surface) =>
      _isWindow(surface) && surface.session.video != null
      ? EditorWindowVideoPicture(surface: surface, look: look)
      : null;

  @override
  Widget? buildControls(BuildContext context, EditSurfaceController surface) =>
      switch (surface.videoControls) {
        null => null,
        _ when _isWindow(surface) => EditorWindowVideoControls(
          surface: surface,
          look: look,
        ),
        final controls => EditorVideoControls(controls: controls, look: look),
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
