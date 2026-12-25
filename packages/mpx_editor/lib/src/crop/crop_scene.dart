import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/crop/crop_frame.dart';
import 'package:mpx_editor/src/crop/crop_policy.dart';

/// The parts of the frame a finger resizes it by.
enum CropHandle {
  /// The top left corner.
  topLeft(-1, -1),

  /// The top right corner.
  topRight(1, -1),

  /// The bottom right corner.
  bottomRight(1, 1),

  /// The bottom left corner.
  bottomLeft(-1, 1),

  /// The top edge.
  top(0, -1),

  /// The right edge.
  right(1, 0),

  /// The bottom edge.
  bottom(0, 1),

  /// The left edge.
  left(-1, 0);

  const CropHandle(this.x, this.y);

  /// The side it moves: -1 the left one, 1 the right one, 0 neither.
  final int x;

  /// The side it moves: -1 the top one, 1 the bottom one, 0 neither.
  final int y;

  /// Whether it moves two sides.
  bool get isCorner => x != 0 && y != 0;
}

/// What to draw: the picture, the frame over it, its handles and its grid.
/// One per frame of a movement; never stored.
///
/// Every place is in the coordinates of the area the canvas gave
/// (`CropController.layout`).
@immutable
final class CropScene {
  /// Creates the scene.
  const CropScene({
    required this.frame,
    required this.shape,
    required this.matrix,
    required this.angle,
    required this.handles,
    required this.grid,
    required this.gridOpacity,
  });

  /// The frame.
  final Rect frame;

  /// The outline to draw it with, and to leave out of the dim.
  final CropShape shape;

  /// From source space (pixels of the upright picture) to the canvas: a
  /// column-major 4x4 matrix, as `Canvas.transform` takes it.
  final Float64List matrix;

  /// The wheel's angle at this moment, in degrees: it moves with the picture,
  /// where the state's is already the end.
  final double angle;

  /// The handles there are and the box that takes each. The boxes may
  /// overlap in a small frame; `CropController.handleAt` chooses.
  final Map<CropHandle, Rect> handles;

  /// The grid's lines.
  final CropGrid grid;

  /// How much of the grid shows, 0 to 1.
  final double gridOpacity;

  /// Where [point] of the picture is on the canvas.
  Offset toCanvas(SourcePoint point) => Offset(
    matrix[0] * point.x + matrix[4] * point.y + matrix[12],
    matrix[1] * point.x + matrix[5] * point.y + matrix[13],
  );

  @override
  bool operator ==(Object other) =>
      other is CropScene &&
      other.frame == frame &&
      other.shape == shape &&
      listEquals(other.matrix, matrix) &&
      other.angle == angle &&
      mapEquals(other.handles, handles) &&
      other.grid == grid &&
      other.gridOpacity == gridOpacity;

  @override
  int get hashCode => Object.hash(
    frame,
    shape,
    Object.hashAll(matrix),
    angle,
    grid,
    gridOpacity,
  );
}
