import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/paint/paint_tool.dart';

/// What the paint opens with again: the brush in hand, what each brush was
/// set to, and whether shapes are filled.
@immutable
final class PaintSettings {
  /// Creates the settings.
  const PaintSettings({
    required this.brush,
    required this.tools,
    required this.fillsShapes,
  });

  /// The brush in hand.
  final PaintBrush brush;

  /// What each brush is set to; one that is missing starts from its standard.
  final Map<PaintBrush, PaintTool> tools;

  /// Whether a new shape is filled.
  final bool fillsShapes;

  @override
  bool operator ==(Object other) =>
      other is PaintSettings &&
      other.brush == brush &&
      mapEquals(other.tools, tools) &&
      other.fillsShapes == fillsShapes;

  @override
  int get hashCode =>
      Object.hash(brush, Object.hashAllUnordered(tools.values), fillsShapes);
}
