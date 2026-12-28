import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';
import 'package:mpx_editor/src/skin/window/window_crop_bar.dart';
import 'package:mpx_editor/src/skin/window/window_tool_bar.dart';

/// A video's bar in a window: the turn and the mirror, the sound, the other
/// tools, what the crop has menus for. The timeline and the quality are over
/// it (`EditorWindowVideoControls`).
class EditorWindowVideoBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorWindowVideoBar({
    required this.surface,
    required this.look,
    this.modes = const [],
    this.end,
    super.key,
  });

  /// The surface.
  final EditSurfaceController surface;

  /// The look.
  final EditorLook look;

  /// The modes that can be entered from here.
  final List<EditMode> modes;

  /// The host's button beside the one that finishes; see `EditorEndSlot`.
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final EditSurfaceController(:session) = surface;
    // There is no crop and no video until the item is open.
    if (surface.canvas == null) {
      return EditorWindowEnds(
        surface: surface,
        look: look,
        end: end,
        children: const [],
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        session.crop,
        session.settings,
        session.video,
      ]),
      builder: (context, _) {
        final hasCrop = surface.value.isHome && surface.home == EditTool.frame;
        return EditorWindowEnds(
          surface: surface,
          look: look,
          end: end,
          children: [
            if (hasCrop)
              ...EditorWindowCropBar.turnsOf(surface, look: look).reversed,
            ?_buildSound(),
            if (surface.value.isHome)
              ...EditorWindowToolBar.toolsOf(
                surface,
                look: look,
                modes: [
                  // Its controls are there.
                  for (final mode in modes)
                    if (mode != EditMode.video) mode,
                ],
              ),
            if (hasCrop) ...EditorWindowCropBar.choicesOf(surface, look: look),
          ],
        );
      },
    );
  }

  Widget? _buildSound() {
    final EditSurfaceController(:session) = surface;
    final video = session.video;
    if (video == null ||
        !video.value.canMute ||
        !session.brief.tools.contains(EditTool.mute)) {
      return null;
    }
    final isMuted = video.value.isMuted;
    return EditorWindowGlyph(
      glyph: isMuted ? look.glyphs.mute : look.glyphs.sound,
      label: look.labels.mute,
      look: look,
      isOn: isMuted,
      onPressed: () {
        if (surface.value.isResting) video.toggleMute();
      },
    );
  }
}
