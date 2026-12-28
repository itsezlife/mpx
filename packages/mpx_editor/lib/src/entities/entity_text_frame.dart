import 'dart:math' as math;
import 'dart:ui';

/// The frame behind a text: one outline around its lines, each as wide as the
/// line, with rounded corners.
abstract final class EntityTextFrame {
  /// The outline around [lines], top to bottom and touching one another. One
  /// without a width (an empty line) parts the frame. [radius] rounds the
  /// corners, where an edge has the room.
  static Path around(List<Rect> lines, {required double radius}) {
    final path = Path();
    var group = <Rect>[];
    void close() {
      if (group.isNotEmpty) {
        _round(path, _outline(_levelled(group, radius)), radius);
      }
      group = [];
    }

    for (final line in lines) {
      if (line.width > 0) {
        group.add(line);
      } else {
        close();
      }
    }
    close();
    return path;
  }

  // Edges nearer than this have no room for a corner between them: the inner
  // one is drawn out. That may bring it near to the next line's, so again
  // until nothing moves; edges only go outwards, to where one was.
  static List<Rect> _levelled(List<Rect> lines, double radius) {
    final least = radius * 1.5;
    List<double> level(
      Iterable<double> of,
      double Function(double, double) outer,
    ) {
      final edges = [...of];
      for (var moved = true; moved;) {
        moved = false;
        for (var i = 1; i < edges.length; i++) {
          if (edges[i - 1] == edges[i]) continue;
          if ((edges[i - 1] - edges[i]).abs() >= least) continue;
          edges[i - 1] = edges[i] = outer(edges[i - 1], edges[i]);
          moved = true;
        }
      }
      return edges;
    }

    final left = level(lines.map((line) => line.left), math.min);
    final right = level(lines.map((line) => line.right), math.max);
    return [
      for (final (i, line) in lines.indexed)
        Rect.fromLTRB(left[i], line.top, right[i], line.bottom),
    ];
  }

  // Clockwise, without points in the middle of a straight edge.
  static List<Offset> _outline(List<Rect> lines) => [
    lines.first.topLeft,
    for (final (i, line) in lines.indexed) ...[
      if (i == 0 || lines[i - 1].right != line.right) ...[
        if (i > 0) Offset(lines[i - 1].right, line.top),
        Offset(line.right, line.top),
      ],
    ],
    lines.last.bottomRight,
    lines.last.bottomLeft,
    for (var i = lines.length - 1; i > 0; i--)
      if (lines[i - 1].left != lines[i].left) ...[
        Offset(lines[i].left, lines[i].top),
        Offset(lines[i - 1].left, lines[i].top),
      ],
  ];

  static void _round(Path path, List<Offset> corners, double radius) {
    for (final (i, corner) in corners.indexed) {
      final before = corners[(i - 1) % corners.length] - corner;
      final after = corners[(i + 1) % corners.length] - corner;
      final reach = math.min(
        radius,
        math.min(before.distance, after.distance) / 2,
      );
      final from = corner + before / before.distance * reach;
      final to = corner + after / after.distance * reach;
      i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
      // This weight makes it a quarter of a circle.
      path.conicTo(corner.dx, corner.dy, to.dx, to.dy, math.sqrt1_2);
    }
    path.close();
  }
}
