import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/shell.dart';
import 'package:mpx_editor/src/skin/colour_panel.dart';
import 'package:mpx_editor/src/skin/column/column_bars.dart';
import 'package:mpx_editor/src/skin/crop_panel.dart';
import 'package:mpx_editor/src/skin/cutout_panel.dart';
import 'package:mpx_editor/src/skin/draw_panel.dart';
import 'package:mpx_editor/src/skin/editor_bars.dart';
import 'package:mpx_editor/src/skin/editor_cover.dart';
import 'package:mpx_editor/src/skin/editor_entry_row.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_notice.dart';
import 'package:mpx_editor/src/skin/editor_prompt.dart';
import 'package:mpx_editor/src/skin/video/video_controls.dart';
import 'package:mpx_editor/src/skin/video_panel.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The preset look of the edit surface, in the host's [look].
///
/// A host changes a part by extending it: [panelOf] for one mode's controls,
/// a `build` method for a bar. One value is changed with [EditorLook.copyWith].
class EditorSkin extends EditSkin {
  /// Creates the skin.
  const EditorSkin([this.look = const EditorLook()]);

  /// The colours, the words and the movements.
  final EditorLook look;

  @override
  Color get background => look.tokens.background;

  @override
  EditSwitchTiming get timing => look.motion.switching;

  @override
  Duration get opening => look.motion.opening;

  @override
  Duration get noticeFade => look.motion.notice;

  @override
  Duration get popupFade => look.motion.popup;

  @override
  double get noticeMargin => look.tokens.noticeMargin;

  @override
  EditorPressTokens get press => look.press;

  @override
  double get barExtent => look.tokens.barExtent;

  @override
  EditSurfaceLayout layoutOf(EditSurfaceController surface) => switch (look
      .formOf(surface)) {
    EditorForm.phone || EditorForm.window => const EditSurfaceLayout$Narrow(),
    EditorForm.column => EditSurfaceLayout$Wide(
      column: look.tokens.column.width,
      margin: look.tokens.column.margin,
      plate: look.tokens.column.plate,
    ),
  };

  // A host puts it on a page of its own, where no surface gives the look.
  Widget _outside(Widget child) =>
      EditorPressScope(tokens: look.press, child: child);

  bool _isColumn(EditSurfaceController surface) =>
      look.formOf(surface) == EditorForm.column;

  // One file per panel.
  @override
  EditModePanel panelOf(EditMode mode) => switch (mode) {
    EditMode.crop => EditorCropPanel(look),
    EditMode.colour => EditorColourPanel(look),
    EditMode.draw => EditorDrawPanel(look),
    EditMode.cutout => EditorCutoutPanel(look),
    EditMode.video => EditorVideoPanel(look),
  };

  @override
  Widget buildToolRow(BuildContext context, EditSurfaceController surface) {
    final modes = [
      for (final mode in EditMode.values)
        if (panelOf(mode).isOffered(surface)) mode,
    ];
    if (_isColumn(surface)) {
      return EditorColumnTools(surface: surface, look: look, modes: modes);
    }
    final isCropHome = surface.home != null && surface.canvas != null;
    EditorToolRow build() => EditorToolRow(
      surface: surface,
      look: look,
      modes: modes,
      homeActions: isCropHome
          ? EditorCropPanel(look).buildHomeActions(surface)
          : const [],
    );
    return isCropHome
        ? ListenableBuilder(
            listenable: surface.session.crop,
            builder: (context, _) => build(),
          )
        : build();
  }

  @override
  Widget buildEntryRow(BuildContext context, EditEntryRow row) =>
      _outside(EditorEntryRow(row: row, look: look));

  @override
  double get videoExtent => EditorVideoControls.extentOf(look);

  @override
  Widget buildVideoControls(BuildContext context, EditVideoControls controls) =>
      _outside(EditorVideoControls(controls: controls, look: look));

  @override
  Widget buildModeBar(
    BuildContext context,
    EditSurfaceController surface,
    Widget? actions,
  ) {
    if (!_isColumn(surface)) {
      return EditorModeBar(surface: surface, look: look, actions: actions);
    }
    return EditorModeBar(
      surface: surface,
      look: look,
      fill: const Color(0x00000000),
      actions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (surface.offersUndo) EditorUndo(surface: surface, look: look),
          if (actions != null) Flexible(child: actions),
        ],
      ),
    );
  }

  @override
  Widget? buildEnds(BuildContext context, EditSurfaceController surface) =>
      _isColumn(surface) && (!surface.slots.hasOwnEnd || surface.offersUndo)
      ? EditorColumnEnds(surface: surface, look: look)
      : null;

  @override
  Widget buildCover(BuildContext context, EditSurfaceController surface) =>
      EditorCover(surface: surface, look: look);

  @override
  Widget buildEyedropper(
    BuildContext context,
    ColorSamples samples,
    EyedropperManner manner,
    ValueChanged<EditColor?> onDone,
  ) => Eyedropper(
    samples: samples,
    manner: manner,
    labels: look.colours,
    onDone: onDone,
  );

  @override
  Widget buildNotice(BuildContext context, EditNotice notice) =>
      EditorNotice(notice: notice, look: look);

  @override
  Widget buildDiscard(BuildContext context, EditPopup$Discard popup) =>
      EditorPrompt(
        look: look,
        title: look.labels.discardTitle,
        text: look.labels.discardText,
        proceed: look.labels.discard,
        onAnswer: popup.answer,
      );
}
