import 'dart:ui' as ui;

import 'package:mpx_core/mpx_core.dart';

/// One text laid out and drawn: the only place that knows how a text entity
/// looks, for the engine, which needs its size, and for the render.
///
/// It works in the entity's own units, source pixels before the placement's
/// scale, so lines break the same at every size it is drawn at.
///
/// For now every text is plain letters in its colour and the system's
/// typeface; styles, typefaces and pictures inside a text are not here yet.
final class EntityTextPainter {
  /// Lays [text] out for a picture of [source] size.
  EntityTextPainter(EditEntity$Text text, {required MediaDimensions source})
    : _paragraph = _layout(text, source);

  final ui.Paragraph _paragraph;

  /// The space it takes.
  SourceSize get size => SourceSize(_paragraph.width, _paragraph.height);

  /// Draws it with its middle at the canvas's origin.
  void paint(ui.Canvas canvas) => canvas.drawParagraph(
    _paragraph,
    ui.Offset(-_paragraph.width / 2, -_paragraph.height / 2),
  );

  /// Lets it go.
  void dispose() => _paragraph.dispose();

  static ui.Paragraph _layout(EditEntity$Text text, MediaDimensions source) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: switch (text.align) {
                EntityTextAlign.start => ui.TextAlign.start,
                EntityTextAlign.center => ui.TextAlign.center,
                EntityTextAlign.end => ui.TextAlign.end,
              },
              textDirection: ui.TextDirection.ltr,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: ui.Color(text.color.argb),
              fontSize: text.size * source.width,
            ),
          )
          ..addText(text.text);
    // The box is as wide as the longest line, not as the lines may get. Up to
    // a whole unit, or the rounding would break that line again.
    final paragraph = builder.build()
      ..layout(ui.ParagraphConstraints(width: text.maxWidth));
    return paragraph..layout(
      ui.ParagraphConstraints(width: paragraph.longestLine.ceilToDouble()),
    );
  }
}

/// The layouts of the texts of one picture, one kept for each text.
final class EntityTextPainters {
  /// Creates the layouts for a picture of [source] size.
  EntityTextPainters(this.source);

  /// The picture's size.
  final MediaDimensions source;

  final Map<EntityId, (EditEntity$Text, EntityTextPainter)> _held = {};

  /// The layout of [text]: the one there is unless something but its place
  /// changed. Kept here: not the caller's to dispose.
  EntityTextPainter of(EditEntity$Text text) {
    if (_held[text.id] case (final laid, final painter)?) {
      if (laid.withPlacement(text.placement) == text) return painter;
      painter.dispose();
    }
    final painter = EntityTextPainter(text, source: source);
    _held[text.id] = (text, painter);
    return painter;
  }

  /// Lets every layout go.
  void dispose() {
    for (final (_, painter) in _held.values) {
      painter.dispose();
    }
    _held.clear();
  }
}
