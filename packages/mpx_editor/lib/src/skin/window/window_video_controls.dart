import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_video_quality.dart';
import 'package:mpx_editor/src/skin/window/window_video_timeline.dart';

/// A video's controls in a window, over its bar: the timeline and under it the
/// quality steps, both always at hand. Those the item has no tool for are left
/// out.
class EditorWindowVideoControls extends StatelessWidget {
  /// The controls of [surface].
  const EditorWindowVideoControls({
    required this.surface,
    required this.look,
    super.key,
  });

  /// The surface; its session edits a video.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The height of the controls of [surface]; zero for a photo, and until the
  /// video is open.
  static double extentOf(EditSurfaceController surface, EditorLook look) =>
      switch (surface.videoControls) {
        final controls? => look.tokens.window.video.extentOf(
          hasTimeline: _hasTimeline(controls),
          hasQuality: _hasQuality(controls),
        ),
        null => 0,
      };

  static bool _hasTimeline(EditVideoControls controls) =>
      controls.tools.contains(EditTool.trim) ||
      controls.tools.contains(EditTool.cover);

  // By the steps the video is offered: a crop leaves the place as it is.
  static bool _hasQuality(EditVideoControls controls) =>
      controls.tools.contains(EditTool.quality) &&
      controls.video.value.quality.steps.length > 1;

  @override
  Widget build(BuildContext context) {
    final controls = surface.videoControls;
    if (controls == null) return const SizedBox.shrink();
    final video = look.tokens.window.video;
    final hasTimeline = _hasTimeline(controls);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: look.tokens.window.wordScale,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasTimeline)
            SizedBox(
              height: video.track.timeline,
              child: EditorWindowVideoTimeline(surface: surface, look: look),
            ),
          if (_hasQuality(controls)) ...[
            if (hasTimeline) SizedBox(height: video.qualityGap),
            SizedBox(
              height: video.quality,
              child: EditorWindowVideoQuality(
                video: controls.video,
                look: look,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
