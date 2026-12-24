import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/session/session.dart';

/// The tools of an item that is not open yet, for a host's page that shows the
/// item and enters a tool from there (`EditSkin.buildEntryRow`).
///
/// It is data only: no session runs while the user looks at the page.
@immutable
final class EditEntryRow {
  /// Creates the row.
  const EditEntryRow({
    required this.tools,
    this.edited = const {},
    this.onEnter,
    this.photoHd,
    this.onPhotoHd,
  });

  /// The row of an item with [tools] and the edit [recipe] so far.
  factory EditEntryRow.of(
    Set<EditTool> tools, {
    EditRecipe? recipe,
    ValueChanged<EditTool>? onEnter,
    bool? photoHd,
    ValueChanged<bool>? onPhotoHd,
  }) {
    final first = <EditMode, EditTool>{};
    for (final tool in EditTool.values) {
      if (!tools.contains(tool)) continue;
      if (EditMode.of(tool) case final mode?)
        first.putIfAbsent(mode, () => tool);
    }
    return EditEntryRow(
      tools: [for (final mode in EditMode.values) ?first[mode]],
      edited: modesIn(recipe),
      onEnter: onEnter,
      photoHd: photoHd,
      onPhotoHd: onPhotoHd,
    );
  }

  /// The modes [recipe] has something of; none for null.
  static Set<EditMode> modesIn(EditRecipe? recipe) => {
    if (recipe?.geometry != null) EditMode.crop,
    if (recipe?.adjust != null) EditMode.colour,
    if (recipe?.paint != null || recipe?.entities != null) EditMode.draw,
    if (recipe?.cutout != null) EditMode.cutout,
    if (recipe?.video != null) EditMode.video,
  };

  /// The first tool of each mode there is, in the order of the modes.
  final List<EditTool> tools;

  /// The modes the item's edit has something of, for a mark on their buttons.
  final Set<EditMode> edited;

  /// Enters a tool; null while none can be entered.
  final ValueChanged<EditTool>? onEnter;

  /// Whether the photo goes in high quality; null where that is no choice.
  final bool? photoHd;

  /// Chooses the quality; null while that cannot be done.
  final ValueChanged<bool>? onPhotoHd;

  @override
  bool operator ==(Object other) =>
      other is EditEntryRow &&
      listEquals(other.tools, tools) &&
      setEquals(other.edited, edited) &&
      other.onEnter == onEnter &&
      other.photoHd == photoHd &&
      other.onPhotoHd == onPhotoHd;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(tools),
    Object.hashAllUnordered(edited),
    onEnter,
    photoHd,
    onPhotoHd,
  );
}
