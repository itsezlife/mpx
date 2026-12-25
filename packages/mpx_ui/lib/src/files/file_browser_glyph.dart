import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Builds [glyph] in the size and colour of the ambient [IconTheme], for a
/// host with an icon set of its own.
typedef FileBrowserGlyphBuilder =
    Widget Function(BuildContext context, FileBrowserGlyph glyph);

/// The pictures a file browser draws, by what they stand for.
enum FileBrowserGlyph {
  /// Leaves a level.
  back,

  /// Opens the search, and marks its field.
  search,

  /// Empties the search field.
  clear,

  /// Closes the search.
  close,

  /// Leads to the files by date.
  sortByDate,

  /// Leads to the files by name.
  sortByName,

  /// The device's own storage.
  deviceStorage,

  /// A card or a drive.
  removableStorage,

  /// A folder, and the app's own.
  folder,

  /// The media library.
  gallery,

  /// The system's file picker, and a root of the host's.
  systemFiles,

  /// No files here.
  noFiles,

  /// No access to a root.
  noAccess;

  /// The stock picture: one line on a 24 grid.
  static Widget stock(BuildContext context, FileBrowserGlyph glyph) {
    final theme = IconTheme.of(context);
    final picture = CustomPaint(
      size: Size.square(theme.size ?? 24),
      painter: _GlyphPainter(glyph, theme.color ?? const Color(0xFFFFFFFF)),
    );
    return switch (glyph) {
      back when Directionality.of(context) == TextDirection.rtl =>
        Transform.flip(flipX: true, child: picture),
      _ => picture,
    };
  }

  Path _path() => switch (this) {
    back =>
      _line(const [Offset(20, 12), Offset(4, 12)])..addPath(
        _line(const [Offset(11, 5), Offset(4, 12), Offset(11, 19)]),
        Offset.zero,
      ),
    search =>
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(11, 11), radius: 7))
        ..moveTo(16, 16)
        ..lineTo(20.5, 20.5),
    clear =>
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
        ..moveTo(9, 9)
        ..lineTo(15, 15)
        ..moveTo(15, 9)
        ..lineTo(9, 15),
    close =>
      Path()
        ..moveTo(6, 6)
        ..lineTo(18, 18)
        ..moveTo(18, 6)
        ..lineTo(6, 18),
    sortByDate =>
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
        ..moveTo(12, 7)
        ..lineTo(12, 12)
        ..lineTo(15.5, 14),
    // An A over a Z, and an arrow down.
    sortByName =>
      Path()
        ..moveTo(4, 10)
        ..lineTo(7, 3)
        ..lineTo(10, 10)
        ..moveTo(5, 8)
        ..lineTo(9, 8)
        ..moveTo(4, 14)
        ..lineTo(10, 14)
        ..lineTo(4, 21)
        ..lineTo(10, 21)
        ..moveTo(17, 4)
        ..lineTo(17, 20)
        ..moveTo(13.5, 16.5)
        ..lineTo(17, 20)
        ..lineTo(20.5, 16.5),
    deviceStorage =>
      Path()
        ..addRRect(_box(6, 2.5, 18, 21.5, 2.5))
        ..moveTo(10.5, 18)
        ..lineTo(13.5, 18),
    // A card with a cut corner and its contacts.
    removableStorage =>
      Path()
        ..moveTo(6, 8)
        ..lineTo(11, 3)
        ..lineTo(18, 3)
        ..lineTo(18, 21)
        ..lineTo(6, 21)
        ..close()
        ..moveTo(12, 7)
        ..lineTo(12, 10)
        ..moveTo(15, 7)
        ..lineTo(15, 10),
    folder =>
      Path()
        ..moveTo(3, 6)
        ..lineTo(3, 19)
        ..lineTo(21, 19)
        ..lineTo(21, 8)
        ..lineTo(12, 8)
        ..lineTo(9.5, 5)
        ..lineTo(3, 5)
        ..close(),
    gallery =>
      Path()
        ..addRRect(_box(3, 3, 21, 21, 3))
        ..addOval(Rect.fromCircle(center: const Offset(8.5, 8.5), radius: 1.7))
        ..moveTo(4.5, 19.5)
        ..lineTo(14.5, 11)
        ..lineTo(21, 16.5),
    systemFiles =>
      Path()
        ..moveTo(14, 3)
        ..lineTo(6, 3)
        ..lineTo(6, 21)
        ..lineTo(18, 21)
        ..lineTo(18, 7)
        ..close()
        ..moveTo(14, 3)
        ..lineTo(14, 7)
        ..lineTo(18, 7),
    noFiles =>
      Path()
        ..moveTo(3, 13)
        ..lineTo(6, 5)
        ..lineTo(18, 5)
        ..lineTo(21, 13)
        ..lineTo(21, 19)
        ..lineTo(3, 19)
        ..close()
        ..moveTo(3, 13)
        ..lineTo(8, 13)
        ..lineTo(9.5, 15.5)
        ..lineTo(14.5, 15.5)
        ..lineTo(16, 13)
        ..lineTo(21, 13),
    noAccess =>
      Path()
        ..addRRect(_box(4, 11, 20, 21, 2.5))
        ..moveTo(8, 11)
        ..lineTo(8, 7)
        ..arcTo(
          Rect.fromCircle(center: const Offset(12, 7), radius: 4),
          math.pi,
          math.pi,
          false,
        )
        ..lineTo(16, 11),
  };

  static Path _line(List<Offset> points) => Path()..addPolygon(points, false);

  static RRect _box(double l, double t, double r, double b, double radius) =>
      RRect.fromLTRBR(l, t, r, b, Radius.circular(radius));
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color);

  final FileBrowserGlyph glyph;
  final Color color;

  static const double _grid = 24;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / _grid, size.height / _grid)
      ..drawPath(
        glyph._path(),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
