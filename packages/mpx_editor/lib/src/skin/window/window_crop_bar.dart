import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mpx_editor/src/crop/crop.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/crop_corners.dart';
import 'package:mpx_editor/src/skin/editor_end_slot.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_entry.dart';
import 'package:mpx_editor/src/skin/menu/editor_menu_policy.dart';
import 'package:mpx_editor/src/skin/window/window_bar.dart';
import 'package:mpx_editor/src/skin/window/window_tool_bar.dart';

/// The crop's bar in a window: the mirror, the turn, the other tools where the
/// surface rests in the crop, the ratios and the corners in menus at their
/// buttons.
class EditorWindowCropBar extends StatelessWidget {
  /// The bar of [surface].
  const EditorWindowCropBar({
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

  /// The host's button beside the one that finishes; see [EditorEndSlot].
  final Widget? end;

  // What the crop does is done to the crop that is open, not to one that
  // leaves.
  static VoidCallback _inCrop(
    EditSurfaceController surface,
    VoidCallback command,
  ) => () {
    if (surface.value.isResting) command();
  };

  /// The mirror and the turn for a bar of [surface], where no wheel has them
  /// beside it. They follow the session's crop.
  static List<Widget> turnsOf(
    EditSurfaceController surface, {
    required EditorLook look,
  }) {
    final EditSurfaceController(:session) = surface;
    final crop = session.crop;
    final tools = session.brief.tools;
    final EditorLook(:labels, :glyphs) = look;
    if (crop.hasWheel) return const [];
    return [
      if (tools.contains(EditTool.mirror))
        EditorWindowGlyph(
          glyph: glyphs.mirror,
          label: labels.mirror,
          look: look,
          isOn: crop.value.geometry?.mirrored ?? false,
          onPressed: _inCrop(surface, crop.mirror),
        ),
      if (tools.contains(EditTool.turn))
        EditorWindowGlyph(
          glyph: glyphs.turn,
          label: labels.turn,
          look: look,
          onPressed: _inCrop(surface, crop.turn),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    // There is no crop until the item is open.
    if (surface.canvas == null) {
      return EditorWindowEnds(
        surface: surface,
        look: look,
        end: end,
        children: const [],
      );
    }
    final EditSurfaceController(:session) = surface;
    final crop = session.crop;
    return ListenableBuilder(
      listenable: Listenable.merge([crop, session.settings]),
      builder: (context, _) => EditorWindowEnds(
        surface: surface,
        look: look,
        end: end,
        children: _buildTools(),
      ),
    );
  }

  List<Widget> _buildTools() => [
    ...turnsOf(surface, look: look),
    ...EditorWindowToolBar.toolsOf(surface, look: look, modes: modes),
    ...choicesOf(surface, look: look),
  ];

  /// The ratios, the corners and the reset for a bar of [surface], those there
  /// are. They follow the session's crop and settings.
  static List<Widget> choicesOf(
    EditSurfaceController surface, {
    required EditorLook look,
  }) {
    final EditSurfaceController(:session) = surface;
    final crop = session.crop;
    final tools = session.brief.tools;
    final EditorLook(:tokens, :labels, :glyphs) = look;
    final small = tokens.window.menuGlyph;
    final reset = crop.value.reset;
    return [
      if (tools.contains(EditTool.ratios) && crop.ratios.length > 1)
        EditorCropRatios(
          surface: surface,
          look: look,
          builder: (open) => EditorWindowGlyph(
            glyph: glyphs.ratios,
            label: labels.ratios,
            look: look,
            size: small,
            isOn: crop.value.ratio != null,
            onPressed: _inCrop(surface, open),
          ),
        ),
      if (EditorCropCorners.isOffered(surface))
        EditorCropCorners(
          surface: surface,
          look: look,
          builder: (open) => EditorWindowGlyph(
            glyph: glyphs.corners,
            label: labels.corners,
            look: look,
            size: small,
            isOn:
                (session.settings.value.cornerRadius ??
                    crop.cornerRadii.first) !=
                crop.cornerRadii.first,
            onPressed: _inCrop(surface, open),
          ),
        ),
      if (reset != CropReset.none)
        EditorWindowGlyph(
          glyph: glyphs.reset,
          label: reset == CropReset.auto ? labels.auto : labels.reset,
          look: look,
          onPressed: _inCrop(surface, crop.reset),
        ),
    ];
  }
}

/// The choice of the crop's ratio, in a menu on the control that [builder]
/// makes.
class EditorCropRatios extends StatelessWidget {
  /// Creates the choice.
  const EditorCropRatios({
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

  static bool _isOn(CropController crop, CropRatio ratio) => switch (ratio) {
    CropRatio$Free() => crop.value.ratio == null,
    _ => crop.isLockedTo(ratio),
  };

  void _open(BuildContext context) {
    final crop = surface.session.crop;
    if (crop.unlockRatio()) return;
    final EditorLook(:labels, :draw) = look;
    unawaited(
      EditorMenu.show(
        context,
        popups: surface.popups,
        label: labels.ratios,
        back: draw.labels.back,
        policy:
            draw.menu ??
            EditorMenuPolicy.forEnvironment(surface.policy.environment),
        tokens: draw.popover,
        listenable: crop,
        entries: () => [
          for (final ratio in crop.ratios)
            EditorMenuEntry$Item(
              label: labels.nameOfRatio(ratio),
              isChecked: _isOn(crop, ratio),
              // The one that is on would fit the frame anew.
              onChosen: () {
                if (!_isOn(crop, ratio)) crop.setRatio(ratio);
              },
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
