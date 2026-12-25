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
import 'package:mpx_editor/src/skin/editor_end_slot.dart';
import 'package:mpx_editor/src/skin/editor_entry_row.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';
import 'package:mpx_editor/src/skin/editor_notice.dart';
import 'package:mpx_editor/src/skin/editor_prompt.dart';
import 'package:mpx_editor/src/skin/video/video_controls.dart';
import 'package:mpx_editor/src/skin/video_panel.dart';
import 'package:mpx_editor/src/skin/window/window_backdrop.dart';
import 'package:mpx_editor/src/skin/window/window_crop_bar.dart';
import 'package:mpx_editor/src/skin/window/window_draw_bars.dart';
import 'package:mpx_editor/src/skin/window/window_tool_bar.dart';
import 'package:mpx_editor/src/skin/window/window_video_bars.dart';
import 'package:mpx_editor/src/surface/surface.dart';

/// The preset look of the edit surface, in the host's [look].
///
/// A host changes a part by extending it: [panelOf] for one mode's controls,
/// a `build` method for a bar. One value is changed with [EditorLook.copyWith].
/// [layoutOf] says where the parts lie.
///
/// The parts of the window form are `EditorWindowCropBar` where the surface
/// rests, for a video `EditorWindowVideoBar` and `EditorWindowVideoControls`,
/// and `EditorWindowModeBar`, `EditorWindowDrawBar` and the panels'
/// controls in a tool. A part of a host's own is a widget in place of one:
///
/// ```dart
/// class OwnSkin extends EditorSkin {
///   const OwnSkin(super.look);
///
///   @override
///   Widget buildBackdrop(BuildContext context) =>
///       const ColoredBox(color: Color(0xE6101010));
/// }
/// ```
class EditorSkin extends EditSkin {
  /// Creates the skin.
  const EditorSkin([this.look = const EditorLook(), this.end]);

  /// The colours, the words and the movements.
  final EditorLook look;

  /// The host's own button beside the one that finishes the edit.
  final EditorEndSlot? end;

  @override
  Color get background => look.tokens.background;

  // The page under the editor is seen where the background lets it through.
  bool get _hasBackdrop =>
      look.form == EditorForm.window && look.tokens.background.a < 1;

  @override
  Widget buildBackdrop(BuildContext context) => _hasBackdrop
      ? Stack(
          fit: StackFit.expand,
          children: [
            EditorBackdrop(look: look),
            super.buildBackdrop(context),
          ],
        )
      : super.buildBackdrop(context);

  @override
  Widget buildOpening(
    BuildContext context,
    Animation<double> share,
    Widget child,
  ) => _hasBackdrop
      ? EditOpening(share: share, child: child)
      : super.buildOpening(context, share, child);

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
  String? get textHint => look.draw.labels.textHint;

  @override
  EditSurfaceLayout layoutOf(EditSurfaceController surface) =>
      switch (look.formOf(surface)) {
        EditorForm.phone => const EditSurfaceLayout$Narrow(),
        EditorForm.window when _isVideo(surface) && surface.home != null =>
          EditSurfaceLayout$Window(
            around: look.tokens.window.video.around,
            width: look.tokens.window.video.barWidth,
            side: look.tokens.window.video.barSide,
            floor: look.tokens.window.video.barFloor,
            gap: look.tokens.window.barGap,
            travel: look.tokens.window.barTravel,
          ),
        EditorForm.window => EditSurfaceLayout$Window(
          around: look.tokens.window.around,
          width: look.tokens.window.barWidth,
          side: look.tokens.window.barSide,
          floor: look.tokens.window.barFloor,
          gap: look.tokens.window.barGap,
          travel: look.tokens.window.barTravel,
        ),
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

  bool _isVideo(EditSurfaceController surface) =>
      surface.session.item is EditItem$Video;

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
    final end = this.end?.builder(context, surface);
    switch (look.formOf(surface)) {
      case EditorForm.column:
        return EditorColumnTools(surface: surface, look: look, modes: modes);
      case EditorForm.window when surface.home != null && _isVideo(surface):
        return EditorWindowVideoBar(
          surface: surface,
          look: look,
          modes: modes,
          end: end,
        );
      case EditorForm.window when surface.home != null:
        return EditorWindowCropBar(
          surface: surface,
          look: look,
          modes: modes,
          end: end,
        );
      case EditorForm.window:
        return EditorWindowToolBar(
          surface: surface,
          look: look,
          modes: modes,
          end: end,
        );
      case EditorForm.phone:
        break;
    }
    final isCropHome = surface.home != null && surface.canvas != null;
    EditorToolRow build() => EditorToolRow(
      surface: surface,
      look: look,
      modes: modes,
      homeActions: isCropHome
          ? EditorCropPanel(look).buildHomeActions(surface)
          : const [],
      end: end,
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
    switch ((look.formOf(surface), surface.value.mode)) {
      case (EditorForm.window, EditMode.crop):
        return EditorWindowCropBar(surface: surface, look: look);
      case (EditorForm.window, EditMode.draw):
        return EditorWindowDrawBar(surface: surface, look: look);
      case (EditorForm.window, EditMode.video):
        return EditorWindowVideoBar(surface: surface, look: look);
      case (EditorForm.window, _):
        return EditorWindowModeBar(
          surface: surface,
          look: look,
          actions: actions,
        );
      case (EditorForm.phone, _):
        return EditorModeBar(surface: surface, look: look, actions: actions);
      case (EditorForm.column, _):
        break;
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
  Widget? buildEnds(BuildContext context, EditSurfaceController surface) {
    if (!_isColumn(surface)) return null;
    final end = this.end?.builder(context, surface);
    return surface.slots.hasOwnEnd && !surface.offersUndo && end == null
        ? null
        : EditorColumnEnds(surface: surface, look: look, end: end);
  }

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
