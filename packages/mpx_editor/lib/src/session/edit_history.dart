import 'package:mpx_core/mpx_core.dart';

/// The recipes one item went through, one for each finished step, and the
/// place the tool the user is in was entered at.
///
/// The recipes share what they have in common, so a step costs what changed.
/// Not exported: a host sees it through the session.
final class EditHistory {
  /// Starts at [first]. At most [depth] steps can be undone, all when null.
  /// With [crossesTools] undo and redo go on past the mark.
  EditHistory(
    EditRecipe first, {
    required this.depth,
    required this.crossesTools,
  }) : _recipes = [first];

  /// The most steps that can be undone.
  final int? depth;

  /// Whether undo and redo pass the mark.
  final bool crossesTools;

  List<EditRecipe> _recipes;
  int _index = 0;
  _Mark? _mark;

  /// The recipe after the last step that stands.
  EditRecipe get current => _recipes[_index];

  /// The recipe at the mark; null without one.
  EditRecipe? get marked => switch (_mark) {
    _Mark(:final recipes, :final index) => recipes[index],
    null => null,
  };

  /// Whether a step can be undone.
  bool get canUndo => _index > (crossesTools ? 0 : _mark?.floor ?? 0);

  /// Whether a step can be redone.
  bool get canRedo => switch (_mark) {
    // What was undone before the mark is not the tool's to redo.
    _Mark(hasSteps: false) when !crossesTools => false,
    _ => _index < _recipes.length - 1,
  };

  /// Adds a step to [recipe] and drops what could be redone. A recipe that is
  /// the current one is no step.
  void push(EditRecipe recipe) {
    if (recipe == current) return;
    _recipes
      ..removeRange(_index + 1, _recipes.length)
      ..add(recipe);
    _index++;
    final mark = _mark?..hasSteps = true;
    if (depth case final depth? when _index > depth) {
      _recipes.removeAt(0);
      _index--;
      if (mark != null && mark.floor > 0) mark.floor--;
    }
  }

  /// Goes a step back, if [canUndo].
  bool undo() {
    if (!canUndo) return false;
    _index--;
    return true;
  }

  /// Goes a step forward, if [canRedo].
  bool redo() {
    if (!canRedo) return false;
    _index++;
    return true;
  }

  /// Sets the mark here, in place of an older one.
  void mark() => _mark = _Mark([..._recipes], _index);

  /// Drops the mark; the steps stay.
  void unmark() => _mark = null;

  /// Makes everything as it was at the mark, and drops the mark.
  void returnToMark() {
    if (_mark case final mark?) {
      _recipes = mark.recipes;
      _index = mark.index;
      _mark = null;
    }
  }
}

final class _Mark {
  _Mark(this.recipes, this.index) : floor = index;

  /// The whole history as it was. A copy: an undo past the mark and a step
  /// from there take away what a cancel has to come back to.
  final List<EditRecipe> recipes;

  /// The place in [recipes].
  final int index;

  /// The same place in the live history, which may forget its oldest steps.
  int floor;

  /// Whether a step was made since.
  bool hasSteps = false;
}
