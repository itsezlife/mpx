import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';
import 'package:mpx_editor/src/shell/edit_entry_row.dart';
import 'package:mpx_editor/src/shell/edit_notice.dart';
import 'package:mpx_editor/src/shell/edit_popups.dart';
import 'package:mpx_editor/src/shell/edit_surface_controller.dart';
import 'package:mpx_editor/src/shell/edit_surface_layout.dart';
import 'package:mpx_editor/src/shell/edit_surface_state.dart';
import 'package:mpx_editor/src/shell/edit_video_controls.dart';

/// What the edit surface looks like. The surface decides what there is, when
/// it comes and what may be touched; a skin builds it.
///
/// Everything is built under the surface's text root and on a `Material`, and
/// is rebuilt when the surface or its session changes. Its buttons call the
/// surface's commands, which drop what is not in time, so a button needs no
/// guard of its own; what an engine takes is the engine's to say.
abstract class EditSkin {
  /// For the skins.
  const EditSkin();

  /// Behind the picture.
  Color get background;

  /// How long the way between tools takes.
  EditSwitchTiming get timing;

  /// The height of the row of tools, and of the bar of an open tool.
  double get barExtent;

  /// Where the regions lie on a surface of [width]: the live class of the
  /// window, whatever the platform. The panels and bars are built for the same
  /// class, `surface.policy.environment.width`.
  EditSurfaceLayout layoutFor(EditWidthClass width) =>
      const EditSurfaceLayout$Narrow();

  /// The controls of [mode]: always the same object for the same mode.
  EditModePanel panelOf(EditMode mode);

  /// What enters the tools, and closes and finishes the edit where
  /// `EditSlots.hasOwnEnd` does not say that the host's bars do.
  Widget buildToolRow(BuildContext context, EditSurfaceController surface);

  /// What closes and finishes the edit, for a layout that has a place for it
  /// apart from the row of tools; null when that row has it.
  Widget? buildEnds(BuildContext context, EditSurfaceController surface) =>
      null;

  /// What enters the tools from a page of the host's that shows the item while
  /// no edit is open. Nothing by default.
  Widget buildEntryRow(BuildContext context, EditEntryRow row) =>
      const SizedBox.shrink();

  /// The height of [buildVideoControls].
  double get videoExtent => 0;

  /// The quick controls of a video, trim, sound, cover and quality, on a page
  /// of the host's that plays it while no tool is open, and in the video's own
  /// tool. [videoExtent] high; nothing by default.
  Widget buildVideoControls(BuildContext context, EditVideoControls controls) =>
      const SizedBox.shrink();

  /// What leaves the open tool, with the panel's [actions] between.
  Widget buildModeBar(
    BuildContext context,
    EditSurfaceController surface,
    Widget? actions,
  );

  /// What lies over the picture and the bars while the session opens its item,
  /// finishes, or could not open it: `surface.session.value` says which.
  Widget buildCover(BuildContext context, EditSurfaceController surface);

  /// What takes a colour from the picture, over the whole canvas: it calls
  /// [onDone] once.
  Widget buildEyedropper(
    BuildContext context,
    ColorSamples samples,
    EyedropperManner manner,
    ValueChanged<EditColor?> onDone,
  ) => Eyedropper(samples: samples, manner: manner, onDone: onDone);

  /// The word to the user, as large as it needs.
  Widget buildNotice(BuildContext context, EditNotice notice);

  /// The prompt before changes are dropped, over the whole surface: it brings
  /// its own barrier.
  Widget buildDiscard(BuildContext context, EditPopup$Discard popup);
}

/// The controls of one mode: a region of the surface with everything a tool
/// needs in it. A skin has one per mode.
///
/// It has no state: what there is to know is in the engines of
/// `surface.session`, which outlive the panel, or in a widget it builds.
abstract class EditModePanel {
  /// For the panels.
  const EditModePanel();

  /// Whether there is something to work with: the row of tools leaves the mode
  /// out when not.
  bool isOffered(EditSurfaceController surface) => true;

  /// The room it takes. It is asked for again when the surface or its session
  /// changes; the picture jumps to another answer while the tool is open, so
  /// keep it the same.
  EditPanelLayout layoutOf(
    BuildContext context,
    EditSurfaceController surface,
  ) => const EditPanelLayout();

  /// What the tool shows over the picture, in the canvas's coordinates: the
  /// engine's scene. It comes and goes with the tool. Where it takes pointers
  /// the canvas gets none, so put what is only painted under an
  /// [IgnorePointer].
  Widget? buildOverlay(BuildContext context, EditSurfaceController surface) =>
      null;

  /// The controls, as high as [EditPanelLayout.extent].
  Widget? buildControls(BuildContext context, EditSurfaceController surface) =>
      null;

  /// What goes between the two buttons that leave the tool: a reset, undo and
  /// redo, tabs.
  Widget? buildActions(BuildContext context, EditSurfaceController surface) =>
      null;
}

/// The room a panel takes.
@immutable
final class EditPanelLayout {
  /// Creates the room.
  const EditPanelLayout({
    this.extent = 0,
    this.margin = EdgeInsets.zero,
    this.fillsColumn = false,
  });

  /// The height of the controls.
  final double extent;

  /// Kept free around the picture, beside what bars and controls cover.
  final EdgeInsets margin;

  /// Whether the controls are made for a column, and take all the height
  /// there is in one. Others stand at its top, [extent] high.
  final bool fillsColumn;

  @override
  bool operator ==(Object other) =>
      other is EditPanelLayout &&
      other.fillsColumn == fillsColumn &&
      other.extent == extent &&
      other.margin == margin;

  @override
  int get hashCode => Object.hash(extent, margin, fillsColumn);
}
