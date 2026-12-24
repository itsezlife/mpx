import 'dart:typed_data';
import 'dart:ui';

import 'package:mpx_core/mpx_core.dart';

/// Traces the edge of a found subject, for the eye and not for the cut: the
/// mask itself decides what stays.
abstract final class CutoutContour {
  /// A finer trace shows no more on a screen.
  static const int _maxSide = 256;

  /// Loops smaller than this, in cells, are stray pixels.
  static const double _leastArea = 12;

  /// The closed loops around [subject], in the still's pixels.
  static List<List<Offset>> trace(SegmentedInstance subject) {
    final SegmentedInstance(:left, :top, :size, :coverage) = subject;
    final longest = size.width > size.height ? size.width : size.height;
    final cell = longest <= _maxSide ? 1.0 : longest / _maxSide;
    // One cell of nothing around, so that every loop closes.
    final columns = (size.width / cell).ceil() + 2;
    final rows = (size.height / cell).ceil() + 2;
    final field = Uint8List(columns * rows);
    for (var row = 1; row < rows - 1; row++) {
      final y = ((row - 0.5) * cell).toInt().clamp(0, size.height - 1);
      for (var column = 1; column < columns - 1; column++) {
        final x = ((column - 0.5) * cell).toInt().clamp(0, size.width - 1);
        field[row * columns + column] = coverage[y * size.width + x];
      }
    }
    return [
      for (final loop in _loops(field, columns, rows))
        if (_area(loop) >= _leastArea)
          [
            for (final Offset(:dx, :dy) in loop)
              Offset(left + (dx - 0.5) * cell, top + (dy - 0.5) * cell),
          ],
    ];
  }

  /// The path through the middles of [loops]' sides, bent towards their
  /// corners.
  static Path smooth(List<List<Offset>> loops) {
    final path = Path();
    for (final loop in loops) {
      final start = Offset.lerp(loop.last, loop.first, 0.5)!;
      path.moveTo(start.dx, start.dy);
      for (var i = 0; i < loop.length; i++) {
        final bend = loop[i];
        final end = Offset.lerp(bend, loop[(i + 1) % loop.length], 0.5)!;
        path.quadraticBezierTo(bend.dx, bend.dy, end.dx, end.dy);
      }
      path.close();
    }
    return path;
  }

  // Marching squares. The edge crosses the side between two neighbouring
  // samples of which one is in; each crossing leads to exactly one other.
  static List<List<Offset>> _loops(Uint8List field, int columns, int rows) {
    bool isIn(int x, int y) => field[y * columns + x] > 127;
    // The side right of a sample has an even number, the one down an odd one.
    int across(int x, int y) => (y * columns + x) * 2;
    int down(int x, int y) => (y * columns + x) * 2 + 1;

    final next = <int, int>{};
    for (var y = 0; y < rows - 1; y++) {
      for (var x = 0; x < columns - 1; x++) {
        final (top, right) = (across(x, y), down(x + 1, y));
        final (bottom, left) = (across(x, y + 1), down(x, y));
        final corners =
            (isIn(x, y) ? 1 : 0) |
            (isIn(x + 1, y) ? 2 : 0) |
            (isIn(x + 1, y + 1) ? 4 : 0) |
            (isIn(x, y + 1) ? 8 : 0);
        // What is in lies on the left hand.
        switch (corners) {
          case 1:
            next[left] = top;
          case 2:
            next[top] = right;
          case 3:
            next[left] = right;
          case 4:
            next[right] = bottom;
          case 5:
            next[left] = top;
            next[right] = bottom;
          case 6:
            next[top] = bottom;
          case 7:
            next[left] = bottom;
          case 8:
            next[bottom] = left;
          case 9:
            next[bottom] = top;
          case 10:
            next[top] = right;
            next[bottom] = left;
          case 11:
            next[bottom] = right;
          case 12:
            next[right] = left;
          case 13:
            next[right] = top;
          case 14:
            next[top] = left;
        }
      }
    }

    Offset place(int side) {
      final sample = side ~/ 2;
      final (x, y) = (sample % columns, sample ~/ columns);
      final from = field[sample];
      final to = field[side.isEven ? sample + 1 : sample + columns];
      final share = (127.5 - from) / (to - from);
      return side.isEven
          ? Offset(x + share, y.toDouble())
          : Offset(x.toDouble(), y + share);
    }

    final loops = <List<Offset>>[];
    while (next.isNotEmpty) {
      final loop = <Offset>[];
      int? side = next.keys.first;
      while (side != null) {
        final following = next.remove(side);
        if (following != null) loop.add(place(side));
        side = following;
      }
      loops.add(loop);
    }
    return loops;
  }

  static double _area(List<Offset> loop) {
    var twice = 0.0;
    for (var i = 0; i < loop.length; i++) {
      final (a, b) = (loop[i], loop[(i + 1) % loop.length]);
      twice += a.dx * b.dy - b.dx * a.dy;
    }
    return twice.abs() / 2;
  }
}
